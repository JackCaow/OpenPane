"""Generate local QA fixtures with python-docx, openpyxl, Pillow and python-pptx."""
from docx import Document
from docx.shared import Inches as Inch
from openpyxl import Workbook
from pptx import Presentation
from pptx.util import Inches, Pt
from pptx.dml.color import RGBColor
from PIL import Image, ImageDraw
from zipfile import ZipFile
from pathlib import Path
pic=Image.new('RGB',(680,170),'#1b3156')
g=ImageDraw.Draw(pic)
for x,y,c in [(135,44,'#ffbe59'),(275,67,'#e9ebf0'),(415,33,'#9dbdeb'),(555,49,'#faf7ef')]:
    g.ellipse((x-y,85-y,x+y,85+y),fill=c)
pic.save("chart.png")
rows=[['物品','数量','单价','金额'],['记录本',12,8.50,102.00],['铅笔',24,2.00,48.00],['放大镜',6,35.00,210.00],['标签纸',10,3.60,36.00],['防水袋',8,12.50,100.00],['合计',None,None,496.00]]
d=Document()
d.add_heading('观察物资领用清单',0)
d.add_paragraph('本机离线阅读测试    /    2026 年 12 月')
d.add_picture('chart.png',width=Inch(5))
d.add_heading('一、物资明细',1)
t=d.add_table(rows=len(rows),cols=4)
for r,row in enumerate(rows):
    for c,v in enumerate(row):
        if v is not None: t.cell(r,c).text=f'{v:.2f}' if isinstance(v,float) else str(v)
d.add_paragraph('核对项目：数量、单价、总金额与空白单元格。')
d.add_page_break()
d.add_heading('二、复核结果',1)
d.add_paragraph('本页为测试数据。').add_run('合计 496.00 元').bold=True
d.save('Mini.docx')
wb=Workbook()
s=wb.active
s.title='物资明细'
s.merge_cells("A1:D1")
s['A1']='观察物资领用清单'
for row in rows: s.append(row)
for row in s.iter_rows(min_row=3,min_col=3):
    for v in row: v.number_format='0.00'
a=wb.create_sheet('复核')
a.append(['项目','比例','结果','备注'])
a.append(['已复核',0.225,'通过','22.5%'])
a['B2'].number_format='0.0%'
a.append(['公式', '=1+2','未缓存',''])
wb.create_sheet('隐藏').sheet_state='hidden'
wb.save('Mini.xlsx')
p=Presentation()
for i,title in enumerate(['自然图鉴 · 观察记录','第二页 · 复核']):
    slide=p.slides.add_slide(p.slide_layouts[6])
    def box(text,x,y,w,h,size):
        sh=slide.shapes.add_textbox(Inches(x),Inches(y),Inches(w),Inches(h))
        r=sh.text_frame.paragraphs[0].add_run()
        r.text=text
        r.font.size=Pt(size)
        r.font.color.rgb=RGBColor.from_string('1B3156')
    box(title,.7,.8,9,1,32)
    box('离线演示    /    0'+str(i+1),.7,1.9,8,.75,16)
    slide.shapes.add_picture('chart.png', Inches(.8),Inches(3),width=Inches(8.4))
    box('样本总额   496.00 元',.7,5.7,8,.7,20)
p.save('Mini.pptx')
Path('reject-broken.docx').write_bytes(b'not a package')
with ZipFile("reject-doctype.docx","w") as z:
    z.writestr("word/document.xml",'<!DOCTYPE d [<!ENTITY x "test">]><d><p><t>&x;</t></p></d>')
