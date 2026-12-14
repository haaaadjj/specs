"""Generate synthetic Open XML and text documents in a new temporary workspace."""

from pathlib import Path
import sys
from zipfile import ZIP_DEFLATED, ZipFile


CONTENT = "http://schemas.openxmlformats.org/package/2006/content-types"
RELATIONS = "http://schemas.openxmlformats.org/package/2006/relationships"
OFFICE = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
PRESENTATION = "http://schemas.openxmlformats.org/presentationml/2006/main"
DRAWING = "http://schemas.openxmlformats.org/drawingml/2006/main"
WORD = "http://schemas.openxmlformats.org/wordprocessingml/2006/main"


def archive(path, parts, main_part, main_type):
    types = (
        f'<Types xmlns="{CONTENT}">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        f'<Override PartName="/{main_part}" ContentType="{main_type}"/>'
        '</Types>'
    )
    root_rels = (
        f'<Relationships xmlns="{RELATIONS}">'
        f'<Relationship Id="rId1" Type="{OFFICE}/officeDocument" Target="{main_part}"/>'
        '</Relationships>'
    )
    with ZipFile(path, "w", compression=ZIP_DEFLATED) as store:
        for name, text in {"[Content_Types].xml": types, "_rels/.rels": root_rels, **parts}.items():
            store.writestr(name, text)


def slide(text):
    return (
        f'<p:sld xmlns:p="{PRESENTATION}" xmlns:a="{DRAWING}"><p:cSld><p:spTree>'
        '<p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr/>'
        '<p:sp><p:nvSpPr><p:cNvPr id="2" name="Text"/><p:cNvSpPr/><p:nvPr/></p:nvSpPr>'
        '<p:spPr/><p:txBody><a:bodyPr/><a:lstStyle/>'
        f'<a:p><a:r><a:t>{text}</a:t></a:r></a:p></p:txBody></p:sp>'
        '</p:spTree></p:cSld></p:sld>'
    )


if __name__ == "__main__":
    root = Path(sys.argv[1])
    root.mkdir()
    archive(root / "sample.pptx", {
        "ppt/presentation.xml":
            f'<p:presentation xmlns:p="{PRESENTATION}" xmlns:r="{OFFICE}">'
            '<p:sldIdLst><p:sldId id="256" r:id="rId2"/><p:sldId id="257" r:id="rId1"/>'
            '</p:sldIdLst></p:presentation>',
        "ppt/_rels/presentation.xml.rels":
            f'<Relationships xmlns="{RELATIONS}">'
            f'<Relationship Id="rId1" Type="{OFFICE}/slide" Target="slides/slide1.xml"/>'
            f'<Relationship Id="rId2" Type="{OFFICE}/slide" Target="slides/slide2.xml"/>'
            f'<Relationship Id="external" Type="{OFFICE}/hyperlink" Target="https://invalid.example/" '
            'TargetMode="External"/></Relationships>',
        "ppt/slides/slide1.xml": slide("Second slide"),
        "ppt/slides/slide2.xml": slide("First slide 🌱"),
    }, "ppt/presentation.xml", "application/vnd.openxmlformats-officedocument.presentationml.presentation.main+xml")
    archive(root / "sample.docx", {
        "word/document.xml": f'<w:document xmlns:w="{WORD}"><w:body>'
        '<w:p><w:r><w:t>Alpha</w:t></w:r><w:r><w:t> β</w:t></w:r></w:p>'
        '<w:p><w:r><w:t>Second paragraph</w:t></w:r></w:p>'
        '</w:body></w:document>',
    }, "word/document.xml", "application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml")
    (root / "sample.txt").write_text("Intro 🌱\n\nSecond section", encoding="utf-8")
    (root / "sample.md").write_text("# Intro\n\nMarkdown café", encoding="utf-8")
    (root / "corrupt.pptx").write_bytes(b"PK\x03\x04 truncated")
    bytes_data = (root / "sample.docx").read_bytes()
    (root / "truncated.docx").write_bytes(bytes_data[:len(bytes_data)//2])
    (root / "oversized.txt").write_bytes(b"A" * 65_537)
    archive(root / "expanded.docx", {"word/document.xml": "A" * 70_000},
            "word/document.xml", "application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml")
