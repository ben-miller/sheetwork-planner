use rustler::{Binary, Env, OwnedBinary};
use serde_json::Value;
use std::collections::HashMap;
use std::path::PathBuf;
use std::sync::{Arc, Mutex, OnceLock};
use typst::diag::{FileError, FileResult, SourceResult};
use typst::foundations::{Bytes, Datetime};
use typst::layout::PagedDocument;
use typst::syntax::{FileId, Source, VirtualPath};
use typst::text::{Font, FontBook};
use typst::utils::LazyHash;
use typst::{Library, LibraryExt, World};

// ── Font loading ──────────────────────────────────────────────────────────────
//
// Problem: load_system_fonts() on macOS finds hundreds of font files including
// large CJK fonts. Loading all of them eagerly (data.to_vec() for every face)
// can put 1-2 GB into memory before any render happens.
//
// Solution: scan font metadata once to build the FontBook (needed by Typst for
// font selection), but store only file paths. Load actual font bytes on demand
// when Typst requests a specific font index, then cache the result.
// Typst typically only needs 5-10 faces for any given document.

enum FaceRef {
    // Normal case: font lives on disk, load when requested.
    File(PathBuf, u32),
    // Rare: font has no file path (in-memory binary source from fontdb).
    // We must copy the bytes now before fontdb's Database is dropped.
    Memory(Arc<Vec<u8>>, u32),
}

struct FontLoader {
    faces: Vec<FaceRef>,
    book: LazyHash<FontBook>,
    cache: Mutex<HashMap<usize, Font>>,
}

impl FontLoader {
    fn new() -> Self {
        let mut db = fontdb::Database::new();
        db.load_system_fonts();

        let mut faces: Vec<FaceRef> = Vec::new();
        let mut book = FontBook::new();

        for face in db.faces() {
            // Temporarily load font data to extract FontInfo for the book.
            // The Font (and its data copy) is dropped at the end of this block.
            let result = db.with_face_data(face.id, |data, face_index| {
                Font::new(Bytes::new(data.to_vec()), face_index)
                    .map(|f| (f.info().clone(), face_index))
            });

            let Some(Some((info, face_index))) = result else {
                continue;
            };

            book.push(info);

            let face_ref = match &face.source {
                fontdb::Source::File(p) => FaceRef::File(p.clone(), face_index),
                fontdb::Source::SharedFile(p, _) => FaceRef::File(p.clone(), face_index),
                // Binary sources: copy bytes now; db is dropped after this fn.
                fontdb::Source::Binary(arc) => {
                    FaceRef::Memory(Arc::new(arc.as_ref().as_ref().to_vec()), face_index)
                }
            };
            faces.push(face_ref);
        }
        // db dropped here — all font data freed except what we explicitly copied.

        FontLoader {
            faces,
            book: LazyHash::new(book),
            cache: Mutex::new(HashMap::new()),
        }
    }

    fn book(&self) -> &LazyHash<FontBook> {
        &self.book
    }

    fn get(&self, index: usize) -> Option<Font> {
        {
            let cache = self.cache.lock().unwrap();
            if let Some(f) = cache.get(&index) {
                return Some(f.clone());
            }
        }

        let font = match self.faces.get(index)? {
            FaceRef::File(path, face_idx) => {
                let data = std::fs::read(path).ok()?;
                Font::new(Bytes::new(data), *face_idx)?
            }
            FaceRef::Memory(arc, face_idx) => {
                Font::new(Bytes::new((**arc).clone()), *face_idx)?
            }
        };

        self.cache.lock().unwrap().insert(index, font.clone());
        Some(font)
    }
}

static FONT_LOADER: OnceLock<FontLoader> = OnceLock::new();
static LIBRARY: OnceLock<LazyHash<Library>> = OnceLock::new();

fn font_loader() -> &'static FontLoader {
    FONT_LOADER.get_or_init(FontLoader::new)
}

fn library() -> &'static LazyHash<Library> {
    LIBRARY.get_or_init(|| LazyHash::new(Library::default()))
}

// ── MinimalWorld (smoke-test renderer) ───────────────────────────────────────

struct MinimalWorld {
    source: Source,
}

impl MinimalWorld {
    fn new(source_text: &str) -> Self {
        let main_id = FileId::new(None, VirtualPath::new("/main.typ"));
        let source = Source::new(main_id, source_text.to_string());
        Self { source }
    }
}

impl World for MinimalWorld {
    fn library(&self) -> &LazyHash<Library> {
        library()
    }

    fn book(&self) -> &LazyHash<FontBook> {
        font_loader().book()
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
        font_loader().get(index)
    }

    fn today(&self, _offset: Option<i64>) -> Option<Datetime> {
        None
    }
}

// ── SheetworkWorld (sheetwork-typst–aware renderer) ────────────────────────────

/// A Typst World that can resolve `@local/sheetwork:0.1.0` package imports
/// from a filesystem path, enabling use of sheetwork-typst for rendering.
struct SheetworkWorld {
    main: Source,
    package_root: std::path::PathBuf,
    source_cache: Mutex<HashMap<FileId, Source>>,
}

impl SheetworkWorld {
    fn new(source_text: &str, package_root: std::path::PathBuf) -> Self {
        let main_id = FileId::new(None, VirtualPath::new("/main.typ"));
        let source = Source::new(main_id, source_text.to_string());
        Self {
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
        library()
    }

    fn book(&self) -> &LazyHash<FontBook> {
        font_loader().book()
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
        font_loader().get(index)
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

fn generate_cv_source(data: &Value) -> String {
    format!(
        "#import \"@local/sheetwork:0.1.0\": *\n\n#let data = {}\n\n#cv_render(data)\n",
        to_typst(data)
    )
}

// ── Compile helper ────────────────────────────────────────────────────────────

fn compile_to_pdf(world: &dyn World) -> Result<Vec<u8>, rustler::Error> {
    let result: typst::diag::Warned<SourceResult<PagedDocument>> = typst::compile(world);
    let document = match result.output {
        Ok(doc) => doc,
        Err(diagnostics) => {
            for diag in diagnostics.iter() {
                eprintln!("[Typst] {}", diag.message);
            }
            return Err(rustler::Error::Atom("compile_error"));
        }
    };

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

/// Render a resolved doc (JSON string) to PDF bytes using sheetwork-typst.
///
/// `doc_json`     — JSON-encoded `%Sheetwork.Doc{}.data` (output of `Sheetwork.Doc.to_json/1`)
/// `package_path` — Filesystem path to the sheetwork-typst package directory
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
        "cv" => generate_cv_source(&data),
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
    // Warm font metadata + library in a background thread.
    // Only font *metadata* (for FontBook) is loaded upfront — not font data.
    // Font data is loaded lazily per-face as Typst requests it.
    std::thread::spawn(|| {
        let _ = font_loader();
        let _ = library();
    });
    let _ = env;
    true
}

rustler::init!("Elixir.Sheetwork.Pdf", load = on_load);
