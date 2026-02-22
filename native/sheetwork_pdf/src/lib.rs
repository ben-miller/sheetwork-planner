use rustler::{Binary, Env, OwnedBinary};
use serde_json::Value;
use std::collections::HashMap;
use std::sync::{Mutex, OnceLock};
use typst::diag::{FileError, FileResult, SourceResult};
use typst::foundations::{Bytes, Datetime};
use typst::layout::PagedDocument;
use typst::syntax::{FileId, Source, VirtualPath};
use typst::text::{Font, FontBook};
use typst::utils::LazyHash;
use typst::{Library, LibraryExt, World};

// ── Fonts ─────────────────────────────────────────────────────────────────────

// Fonts are expensive to load — do it once at NIF load time.
static FONTS: OnceLock<Vec<Font>> = OnceLock::new();

fn fonts() -> &'static Vec<Font> {
    FONTS.get_or_init(|| {
        let mut db = fontdb::Database::new();
        db.load_system_fonts();
        let mut fonts = Vec::new();
        for face in db.faces() {
            if let Some(font) = db
                .with_face_data(face.id, |data, index| {
                    Font::new(Bytes::new(data.to_vec()), index)
                })
                .flatten()
            {
                fonts.push(font);
            }
        }
        fonts
    })
}

// ── MinimalWorld (smoke-test renderer) ───────────────────────────────────────

struct MinimalWorld {
    library: LazyHash<Library>,
    book: LazyHash<FontBook>,
    source: Source,
}

impl MinimalWorld {
    fn new(source_text: &str) -> Self {
        let mut book = FontBook::new();
        for font in fonts() {
            book.push(font.info().clone());
        }
        let main_id = FileId::new(None, VirtualPath::new("/main.typ"));
        let source = Source::new(main_id, source_text.to_string());
        Self {
            library: LazyHash::new(Library::default()),
            book: LazyHash::new(book),
            source,
        }
    }
}

impl World for MinimalWorld {
    fn library(&self) -> &LazyHash<Library> {
        &self.library
    }

    fn book(&self) -> &LazyHash<FontBook> {
        &self.book
    }

    fn main(&self) -> FileId {
        self.source.id()
    }

    fn source(&self, id: FileId) -> FileResult<Source> {
        if id == self.source.id() {
            Ok(self.source.clone())
        } else {
            Err(FileError::NotFound(std::path::PathBuf::new()))
        }
    }

    fn file(&self, _id: FileId) -> FileResult<Bytes> {
        Err(FileError::NotFound(std::path::PathBuf::new()))
    }

    fn font(&self, index: usize) -> Option<Font> {
        fonts().get(index).cloned()
    }

    fn today(&self, _offset: Option<i64>) -> Option<Datetime> {
        None
    }
}

// ── SheetworkWorld (sheetwork-lib–aware renderer) ────────────────────────────

/// A Typst World that can resolve `@local/sheetwork:0.1.0` package imports
/// from a filesystem path, enabling use of sheetwork-lib for rendering.
struct SheetworkWorld {
    library: LazyHash<Library>,
    book: LazyHash<FontBook>,
    main: Source,
    package_root: std::path::PathBuf,
    source_cache: Mutex<HashMap<FileId, Source>>,
}

impl SheetworkWorld {
    fn new(source_text: &str, package_root: std::path::PathBuf) -> Self {
        let mut book = FontBook::new();
        for font in fonts() {
            book.push(font.info().clone());
        }
        let main_id = FileId::new(None, VirtualPath::new("/main.typ"));
        let source = Source::new(main_id, source_text.to_string());
        Self {
            library: LazyHash::new(Library::default()),
            book: LazyHash::new(book),
            main: source,
            package_root,
            source_cache: Mutex::new(HashMap::new()),
        }
    }

    fn resolve_package_file(&self, id: FileId) -> FileResult<Source> {
        let spec = id.package().ok_or(FileError::NotFound(std::path::PathBuf::new()))?;

        if spec.namespace.as_str() != "local" || spec.name.as_str() != "sheetwork" {
            return Err(FileError::NotFound(std::path::PathBuf::new()));
        }

        // Check the cache first.
        {
            let cache = self.source_cache.lock().unwrap();
            if let Some(src) = cache.get(&id) {
                return Ok(src.clone());
            }
        }

        let vpath = id.vpath().as_rootless_path();
        let full_path = self.package_root.join(vpath);
        let text = std::fs::read_to_string(&full_path).map_err(|_| FileError::NotFound(full_path.clone()))?;
        let source = Source::new(id, text);

        self.source_cache.lock().unwrap().insert(id, source.clone());
        Ok(source)
    }
}

impl World for SheetworkWorld {
    fn library(&self) -> &LazyHash<Library> {
        &self.library
    }

    fn book(&self) -> &LazyHash<FontBook> {
        &self.book
    }

    fn main(&self) -> FileId {
        self.main.id()
    }

    fn source(&self, id: FileId) -> FileResult<Source> {
        if id == self.main.id() {
            return Ok(self.main.clone());
        }
        self.resolve_package_file(id)
    }

    fn file(&self, id: FileId) -> FileResult<Bytes> {
        // Serve binary files (including typst.toml) from the package root.
        // Typst reads typst.toml to discover the package entrypoint.
        if let Some(spec) = id.package() {
            if spec.namespace.as_str() == "local" && spec.name.as_str() == "sheetwork" {
                let vpath = id.vpath().as_rootless_path();
                let full_path = self.package_root.join(vpath);
                let bytes = std::fs::read(&full_path)
                    .map_err(|_| FileError::NotFound(full_path.clone()))?;
                return Ok(Bytes::new(bytes));
            }
        }
        Err(FileError::NotFound(std::path::PathBuf::new()))
    }

    fn font(&self, index: usize) -> Option<Font> {
        fonts().get(index).cloned()
    }

    fn today(&self, _offset: Option<i64>) -> Option<Datetime> {
        None
    }
}

// ── JSON → Typst literal serialization ───────────────────────────────────────

/// Recursively serialize a JSON value into a Typst literal expression.
fn to_typst(v: &Value) -> String {
    match v {
        Value::Null => "none".to_string(),
        Value::Bool(b) => b.to_string(),
        Value::Number(n) => n.to_string(),
        Value::String(s) => {
            let escaped = s
                .replace('\\', "\\\\")
                .replace('"', "\\\"")
                .replace('\n', "\\n")
                .replace('\r', "");
            format!("\"{}\"", escaped)
        }
        Value::Array(arr) => {
            if arr.is_empty() {
                return "()".to_string();
            }
            let items: Vec<String> = arr.iter().map(to_typst).collect();
            // Single-element arrays need a trailing comma to stay arrays.
            if arr.len() == 1 {
                format!("({},)", items[0])
            } else {
                format!("({})", items.join(", "))
            }
        }
        Value::Object(obj) => {
            if obj.is_empty() {
                return "(:)".to_string();
            }
            let pairs: Vec<String> = obj
                .iter()
                .map(|(k, v)| format!("{}: {}", k, to_typst(v)))
                .collect();
            format!("({})", pairs.join(", "))
        }
    }
}

// ── Typst source generation ───────────────────────────────────────────────────

fn generate_basic_source(data: &Value) -> String {
    format!(
        "#import \"@local/sheetwork:0.1.0\": *\n\n#let data = {}\n\n#basic_template(data)\n",
        to_typst(data)
    )
}

fn generate_weekly_source(data: &Value) -> String {
    format!(
        "#import \"@local/sheetwork:0.1.0\": *\n\n#let data = {}\n\n#weekly_render(data)\n",
        to_typst(data)
    )
}

// ── Compile helper ────────────────────────────────────────────────────────────

fn compile_to_pdf(world: &dyn World) -> Result<Vec<u8>, rustler::Error> {
    let result: typst::diag::Warned<SourceResult<PagedDocument>> = typst::compile(world);
    let document = result
        .output
        .map_err(|_| rustler::Error::Atom("compile_error"))?;

    typst_pdf::pdf(&document, &typst_pdf::PdfOptions::default())
        .map_err(|_| rustler::Error::Atom("pdf_error"))
}

// ── NIFs ──────────────────────────────────────────────────────────────────────

#[rustler::nif(schedule = "DirtyCpu")]
fn render_hello<'a>(env: Env<'a>) -> Result<Binary<'a>, rustler::Error> {
    let source = "#set page(width: 10cm, height: 5cm)\nHello from Typst.";
    let world = MinimalWorld::new(source);
    let pdf = compile_to_pdf(&world)?;

    let mut owned = OwnedBinary::new(pdf.len()).ok_or(rustler::Error::Atom("oom"))?;
    owned.as_mut_slice().copy_from_slice(&pdf);
    Ok(owned.release(env))
}

/// Render a resolved doc (JSON string) to PDF bytes using sheetwork-lib.
///
/// `doc_json`     — JSON-encoded `%Sheetwork.Doc{}.data` (output of `Sheetwork.Doc.to_json/1`)
/// `package_path` — Filesystem path to the sheetwork-lib package directory
#[rustler::nif(schedule = "DirtyCpu")]
fn render<'a>(
    env: Env<'a>,
    doc_json: String,
    package_path: String,
) -> Result<Binary<'a>, rustler::Error> {
    let data: Value =
        serde_json::from_str(&doc_json).map_err(|_| rustler::Error::Atom("invalid_json"))?;

    let template = data
        .get("template")
        .and_then(Value::as_str)
        .unwrap_or("basic");

    let source = match template {
        "basic" => generate_basic_source(&data),
        "weekly" => generate_weekly_source(&data),
        _ => return Err(rustler::Error::Atom("unknown_template")),
    };

    let package_root = std::path::PathBuf::from(package_path);
    let world = SheetworkWorld::new(&source, package_root);
    let pdf = compile_to_pdf(&world)?;

    let mut owned = OwnedBinary::new(pdf.len()).ok_or(rustler::Error::Atom("oom"))?;
    owned.as_mut_slice().copy_from_slice(&pdf);
    Ok(owned.release(env))
}

fn on_load(env: Env, _info: rustler::Term) -> bool {
    // Heat the font cache in a background thread so startup isn't blocked.
    // If a request arrives before loading finishes, it waits on the OnceLock.
    std::thread::spawn(|| {
        let _ = fonts();
    });
    let _ = env;
    true
}

rustler::init!("Elixir.Sheetwork.Pdf", load = on_load);
