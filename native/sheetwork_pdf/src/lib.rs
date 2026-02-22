use rustler::{Binary, Env, OwnedBinary};
use typst::diag::{FileError, FileResult, SourceResult};
use typst::foundations::{Bytes, Datetime};
use typst::layout::PagedDocument;
use typst::syntax::{FileId, Source, VirtualPath};
use typst::text::{Font, FontBook};
use typst::utils::LazyHash;
use typst::{Library, LibraryExt, World};

struct MinimalWorld {
    library: LazyHash<Library>,
    book: LazyHash<FontBook>,
    source: Source,
    fonts: Vec<Font>,
}

impl MinimalWorld {
    fn new(source_text: &str) -> Self {
        let fonts = load_system_fonts();
        let mut book = FontBook::new();
        for font in &fonts {
            book.push(font.info().clone());
        }
        let main_id = FileId::new(None, VirtualPath::new("/main.typ"));
        let source = Source::new(main_id, source_text.to_string());
        Self {
            library: LazyHash::new(Library::default()),
            book: LazyHash::new(book),
            source,
            fonts,
        }
    }
}

fn load_system_fonts() -> Vec<Font> {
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
        self.fonts.get(index).cloned()
    }

    fn today(&self, _offset: Option<i64>) -> Option<Datetime> {
        None
    }
}

#[rustler::nif(schedule = "DirtyCpu")]
fn render_hello<'a>(env: Env<'a>) -> Result<Binary<'a>, rustler::Error> {
    let source = "#set page(width: 10cm, height: 5cm)\nHello from Typst.";
    let world = MinimalWorld::new(source);

    let result: typst::diag::Warned<SourceResult<PagedDocument>> = typst::compile(&world);
    let document = result
        .output
        .map_err(|_| rustler::Error::Atom("compile_error"))?;

    let pdf = typst_pdf::pdf(&document, &typst_pdf::PdfOptions::default())
        .map_err(|_| rustler::Error::Atom("pdf_error"))?;

    let mut owned = OwnedBinary::new(pdf.len()).ok_or(rustler::Error::Atom("oom"))?;
    owned.as_mut_slice().copy_from_slice(&pdf);
    Ok(owned.release(env))
}

rustler::init!("Elixir.Sheetwork.Pdf");
