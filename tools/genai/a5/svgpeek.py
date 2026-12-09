from svglib.svglib import svg2rlg
from reportlab.graphics import renderPDF
import pypdfium2 as pdfium, sys, io
def render(n, out):
    d=svg2rlg(f'assets/ui/{n}.svg'); b=io.BytesIO(); renderPDF.drawToFile(d,'D:/hll-genai/a5/old/t.pdf')
    pdf=pdfium.PdfDocument('D:/hll-genai/a5/old/t.pdf'); pdf[0].render(scale=1).to_pil().save(out)
for n in sys.argv[1:]:
    render(n, f'D:/hll-genai/a5/old/{n}.png')
