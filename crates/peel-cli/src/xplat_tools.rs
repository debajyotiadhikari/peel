use anyhow::{bail, Context, Result};
use core_engine::atomic::clean_stem;
use lopdf::content::{Content, Operation};
use lopdf::{dictionary, Document, Object, ObjectId, Stream};
use std::collections::BTreeMap;
use std::io::Read;
use std::path::{Path, PathBuf};

/// Convert an image (PNG/JPG/WebP/TIFF/BMP/GIF) into a valid single-page PDF using pure Rust.
pub fn image_to_pdf(src: &Path, dst: &Path) -> Result<()> {
    let img = image::open(src)
        .with_context(|| format!("failed to decode image: {}", src.display()))?;
    let rgb = img.to_rgb8();
    let (w, h) = (rgb.width(), rgb.height());
    if w == 0 || h == 0 {
        bail!("image has zero dimensions");
    }

    let mut jpeg_bytes = Vec::new();
    let mut enc = image::codecs::jpeg::JpegEncoder::new_with_quality(&mut jpeg_bytes, 90);
    enc.encode(rgb.as_raw(), w, h, image::ExtendedColorType::Rgb8)
        .context("failed to encode image as JPEG for PDF embedding")?;

    // Page size in points (72 dpi, capped nicely while preserving exact aspect ratio)
    let page_w = w as f32;
    let page_h = h as f32;

    let mut doc = Document::with_version("1.5");
    let pages_id = doc.new_object_id();

    let img_stream = Stream::new(
        dictionary! {
            "Type" => "XObject",
            "Subtype" => "Image",
            "Width" => w as i64,
            "Height" => h as i64,
            "ColorSpace" => "DeviceRGB",
            "BitsPerComponent" => 8i64,
            "Filter" => "DCTDecode",
        },
        jpeg_bytes,
    );
    let img_id = doc.add_object(img_stream);

    let content = Content {
        operations: vec![
            Operation::new("q", vec![]),
            Operation::new(
                "cm",
                vec![
                    page_w.into(),
                    0.into(),
                    0.into(),
                    page_h.into(),
                    0.into(),
                    0.into(),
                ],
            ),
            Operation::new("Do", vec![Object::Name(b"Im0".to_vec())]),
            Operation::new("Q", vec![]),
        ],
    };
    let content_id = doc.add_object(Stream::new(dictionary! {}, content.encode()?));

    let resources_id = doc.add_object(dictionary! {
        "XObject" => dictionary! {
            "Im0" => img_id,
        }
    });

    let page_id = doc.add_object(dictionary! {
        "Type" => "Page",
        "Parent" => pages_id,
        "MediaBox" => vec![0.into(), 0.into(), page_w.into(), page_h.into()],
        "Resources" => resources_id,
        "Contents" => content_id,
    });

    let pages = dictionary! {
        "Type" => "Pages",
        "Kids" => vec![page_id.into()],
        "Count" => 1i64,
    };
    doc.objects.insert(pages_id, Object::Dictionary(pages));

    let catalog_id = doc.add_object(dictionary! {
        "Type" => "Catalog",
        "Pages" => pages_id,
    });
    doc.trailer.set("Root", catalog_id);
    doc.compress();
    doc.save(dst)
        .with_context(|| format!("failed to save PDF: {}", dst.display()))?;
    Ok(())
}

/// Merge two or more PDF files into a single PDF using pure Rust (lopdf).
pub fn pdf_merge(inputs: &[PathBuf], dst: &Path) -> Result<usize> {
    if inputs.is_empty() {
        bail!("no input PDF files provided");
    }

    let mut max_id = 1u32;
    let mut documents_pages: BTreeMap<ObjectId, Object> = BTreeMap::new();
    let mut documents_objects: BTreeMap<ObjectId, Object> = BTreeMap::new();
    let mut document = Document::with_version("1.5");

    for path in inputs {
        let mut doc = Document::load(path)
            .with_context(|| format!("failed to load PDF: {}", path.display()))?;
        doc.renumber_objects_with(max_id);
        max_id = doc.max_id + 1;

        for (_, object_id) in doc.get_pages() {
            let page_obj = doc
                .get_object(object_id)
                .with_context(|| format!("missing page object in {}", path.display()))?
                .to_owned();
            documents_pages.insert(object_id, page_obj);
        }
        documents_objects.extend(doc.objects);
    }

    if documents_pages.is_empty() {
        bail!("no pages found in input PDFs");
    }

    let mut catalog_object: Option<(ObjectId, Object)> = None;
    let mut pages_object: Option<(ObjectId, Object)> = None;

    for (object_id, object) in documents_objects.iter() {
        match object.type_name().unwrap_or("") {
            "Catalog" => {
                if catalog_object.is_none() {
                    catalog_object = Some((*object_id, object.clone()));
                }
            }
            "Pages" => {
                if let Ok(dictionary) = object.as_dict() {
                    let mut dictionary = dictionary.clone();
                    if let Some((_, ref object)) = pages_object {
                        if let Ok(old_dictionary) = object.as_dict() {
                            dictionary.extend(old_dictionary);
                        }
                    }
                    pages_object = Some((
                        if let Some((id, _)) = pages_object {
                            id
                        } else {
                            *object_id
                        },
                        Object::Dictionary(dictionary),
                    ));
                }
            }
            "Page" | "Outlines" | "Outline" => {}
            _ => {
                document.objects.insert(*object_id, object.clone());
            }
        }
    }

    let Some((pages_id, pages_obj)) = pages_object else {
        bail!("input PDFs are missing a Pages tree");
    };
    let Some((catalog_id, catalog_obj)) = catalog_object else {
        bail!("input PDFs are missing a Catalog");
    };

    let page_count = documents_pages.len();
    for (object_id, object) in documents_pages.iter() {
        if let Ok(dictionary) = object.as_dict() {
            let mut dictionary = dictionary.clone();
            dictionary.set("Parent", pages_id);
            document
                .objects
                .insert(*object_id, Object::Dictionary(dictionary));
        }
    }

    if let Ok(dictionary) = pages_obj.as_dict() {
        let mut dictionary = dictionary.clone();
        dictionary.set("Count", page_count as u32);
        dictionary.set(
            "Kids",
            documents_pages
                .keys()
                .map(|&id| Object::Reference(id))
                .collect::<Vec<_>>(),
        );
        document
            .objects
            .insert(pages_id, Object::Dictionary(dictionary));
    }

    if let Ok(dictionary) = catalog_obj.as_dict() {
        let mut dictionary = dictionary.clone();
        dictionary.set("Pages", pages_id);
        dictionary.remove(b"Outlines");
        document
            .objects
            .insert(catalog_id, Object::Dictionary(dictionary));
    }

    document.trailer.set("Root", catalog_id);
    document.max_id = max_id;
    document.renumber_objects();
    document.adjust_zero_pages();
    document.save(dst)
        .with_context(|| format!("failed to save merged PDF: {}", dst.display()))?;
    Ok(page_count)
}

/// Split a PDF into individual single-page PDFs beside the original.
pub fn pdf_split(src: &Path) -> Result<Vec<PathBuf>> {
    let doc = Document::load(src)
        .with_context(|| format!("failed to load PDF: {}", src.display()))?;
    let pages = doc.get_pages();
    if pages.is_empty() {
        bail!("PDF contains no pages");
    }

    let parent = src.parent().unwrap_or_else(|| Path::new("."));
    let stem = clean_stem(src);
    let out_dir = parent.join(format!("{stem}-pages"));
    std::fs::create_dir_all(&out_dir)
        .with_context(|| format!("failed to create folder: {}", out_dir.display()))?;

    let all_page_nums: Vec<u32> = pages.keys().copied().collect();
    let mut outputs = Vec::new();
    for (idx, &keep) in all_page_nums.iter().enumerate() {
        let mut single = doc.clone();
        let drop_pages: Vec<u32> = all_page_nums
            .iter()
            .copied()
            .filter(|&p| p != keep)
            .collect();
        if !drop_pages.is_empty() {
            single.delete_pages(&drop_pages);
        }
        single.prune_objects();
        let out_path = out_dir.join(format!("{stem}-page-{:02}.pdf", idx + 1));
        single
            .save(&out_path)
            .with_context(|| format!("failed to write {}", out_path.display()))?;
        outputs.push(out_path);
    }
    Ok(outputs)
}

/// Scan an image for QR code(s) completely offline using pure Rust (image + rqrr).
pub fn scan_qr(src: &Path) -> Result<Vec<String>> {
    let img = image::open(src)
        .with_context(|| format!("failed to decode image: {}", src.display()))?
        .to_luma8();
    let mut prepared = rqrr::PreparedImage::prepare(img);
    let grids = prepared.detect_grids();
    let mut results = Vec::new();
    for g in grids {
        if let Ok((_, content)) = g.decode() {
            results.push(content);
        }
    }
    Ok(results)
}

/// Extract clean readable text from a .docx file using pure Rust (zip + word/document.xml).
pub fn docx_to_txt(src: &Path, dst: &Path) -> Result<usize> {
    let file = std::fs::File::open(src)
        .with_context(|| format!("failed to open DOCX: {}", src.display()))?;
    let mut archive = zip::ZipArchive::new(file)
        .with_context(|| format!("invalid DOCX archive: {}", src.display()))?;
    let mut xml_file = archive
        .by_name("word/document.xml")
        .context("DOCX is missing word/document.xml")?;
    let mut xml = String::new();
    xml_file
        .read_to_string(&mut xml)
        .context("failed to read word/document.xml")?;

    let mut out = String::new();
    let mut pos = 0;
    while let Some(rel) = xml[pos..].find('<') {
        let lt = pos + rel;
        let Some(gt_rel) = xml[lt..].find('>') else {
            break;
        };
        let gt = lt + gt_rel;
        let tag = &xml[lt + 1..gt];

        if tag.starts_with("w:t ") || tag == "w:t" {
            let content_start = gt + 1;
            if let Some(end_rel) = xml[content_start..].find("</w:t>") {
                let raw = &xml[content_start..content_start + end_rel];
                out.push_str(&unescape_xml(raw));
                pos = content_start + end_rel + 6;
                continue;
            }
        } else if tag == "/w:p" {
            out.push('\n');
        } else if tag.starts_with("w:br") {
            out.push('\n');
        } else if tag.starts_with("w:tab") {
            out.push('\t');
        }
        pos = gt + 1;
    }

    let cleaned = out.trim().to_string();
    std::fs::write(dst, &cleaned)
        .with_context(|| format!("failed to write TXT: {}", dst.display()))?;
    Ok(cleaned.len())
}

fn unescape_xml(s: &str) -> String {
    s.replace("&amp;", "&")
        .replace("&lt;", "<")
        .replace("&gt;", ">")
        .replace("&quot;", "\"")
        .replace("&apos;", "'")
}
