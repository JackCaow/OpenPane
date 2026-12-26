package com.openpane.mini;

import android.graphics.*;
import android.text.TextPaint;
import java.io.IOException;
import java.math.BigDecimal;
import java.text.*;
import java.util.*;
import static com.openpane.mini.PackageReader.*;
import static com.openpane.mini.MiniDocument.*;
import com.openpane.mini.MiniDocument.Page;

/** A sparse grid split into addressable page bands. Only saved values are displayed. */
final class Workbook {
    private final MiniDocument doc;
    private final List<String> strings=new ArrayList<>();
    private final List<Integer> formats=new ArrayList<>();
    private final Map<Integer,String> custom=new HashMap<>();
    private boolean date1904;
    private int cellCount;
    private static final int ROWS=40,COLS=12,CW=140,RH=32,X=66,Y=76;
    private final TextPaint ink=paint(15,INK,false),head=paint(15,NAVY,true);
    Workbook(MiniDocument doc) { this.doc=doc; }

    void load() throws IOException {
        String main="xl/workbook.xml";
        Map<String,String> links=doc.source.links(main);
        if (doc.source.exists("xl/sharedStrings.xml")) doc.source.scan("xl/sharedStrings.xml","|si|",n->{
            check(strings.size()<120000);
            strings.add(n.text());
        });
        if (doc.source.exists("xl/styles.xml")) doc.source.scan("xl/styles.xml","|numFmt|cellXfs|",n->{
            if ("numFmt".equals(n.tag)) custom.put(n.number("numFmtId",-1),n.attr("formatCode"));
            else for (Node style:n.all("xf")) formats.add(style.number("numFmtId",0));
        });
        doc.source.scan(main,"|workbookPr|sheet|",n->{
            if ("workbookPr".equals(n.tag)) {
                date1904="1".equals(n.attr("date1904")) || "true".equals(n.attr("date1904"));
                return;
            }
            if (n.attr("state").toLowerCase(Locale.ROOT).contains("hidden")) return;
            String path=links.get(n.attr("rid"));
            check(path!=null);
            if (path.startsWith("xl/worksheets/")) new Sheet(n.attr("name")).load(path);
        });
    }
    private String value(Node c) throws IOException {
        String type=c.attr("t"),s=c.child("v").value;
        if ("inlineStr".equals(type)) return c.child("is").text();
        if ("s".equals(type)) {
            int i=Integer.parseInt(s);
            check(i>=0 && i<strings.size());
            return strings.get(i);
        }
        if (s.isEmpty()) return c.child("f")!=EMPTY?"[未缓存]":"";
        if ("b".equals(type)) return "1".equals(s)?"TRUE":"FALSE";
        if (!type.isEmpty() && !"n".equals(type)) return s;
        int index=c.number("s",0);
        int id=index>=0 && index<formats.size()?formats.get(index):0;
        String pattern=custom.getOrDefault(id,"");
        try {
            BigDecimal num=new BigDecimal(s);
            if (Math.abs((long)num.scale())>300 || s.length()>256) return s;
            if ((id>=14 && id<=22) || pattern.toLowerCase(Locale.ROOT).contains("yy")) {
                double days=num.doubleValue();
                if (days<0 || days>2958465) return s;
                if (!date1904 && (long)days==60 && id!=18 && id!=19 && id!=20 && id!=21) return "1900-02-29";
                long epoch=date1904?24107:days<60?25568:25569;
                SimpleDateFormat date=new SimpleDateFormat(id>=18 && id<=21?"HH:mm:ss":
                    id==22 || pattern.contains(":")?"yyyy-MM-dd HH:mm:ss":"yyyy-MM-dd",Locale.ROOT);
                date.setTimeZone(TimeZone.getTimeZone("UTC"));
                return date.format(new Date(Math.round((days-epoch)*86400000)));
            }
            switch(id) {
                case 1: pattern="0";break;
                case 2: pattern="0.00";break;
                case 3: pattern="#,##0";break;
                case 4: pattern="#,##0.00";break;
                case 9: pattern="0%";break;
                case 10: pattern="0.00%";break;
            }
            if (pattern.length()<=40 && pattern.matches("[0#,]+(\\.[0#]+)?%?")) {
                DecimalFormat f=new DecimalFormat(pattern,DecimalFormatSymbols.getInstance(Locale.US));
                f.setRoundingMode(java.math.RoundingMode.HALF_UP);
                return f.format(num);
            }
            return num.stripTrailingZeros().toPlainString();
        } catch (IllegalArgumentException ex) { return s; }
    }
    private static int address(String ref) throws IOException {
        int col=0,k=0;
        while (k<ref.length() && ref.charAt(k)>='A' && ref.charAt(k)<='Z') col=col*26+ref.charAt(k++)-'A'+1;
        check(k<=3 && col>=1 && col<=16384);
        int row=Integer.parseInt(ref.substring(k));
        check(row>=1 && row<=50000);
        return (row-1)*16384+(col-1);
    }
    private static String letter(int value) {
        String s="";
        for (int i=value+1;i>0;i=(i-1)/26) s=(char)('A'+(i-1)%26)+s;
        return s;
    }
    private static int id(int r,int c) { return r*16384+c; }
    private final class Sheet {
        final String name;
        final Map<Integer,String> values=new HashMap<>();
        final Map<Integer,Integer> merges=new HashMap<>();
        final Set<Integer> covered=new HashSet<>();
        int rows=1,cols=1,mergeArea;
        Sheet(String name) { this.name=name; }
        void load(String file) throws IOException {
            doc.source.scan(file,"|c|mergeCell|",n->{
                if (n.tag.equals("c")) {
                    String s=value(n);
                    if (s.isEmpty()) return;
                    check(++cellCount<=100000);
                    int key=address(n.attr("r"));
                    values.put(key,s);
                    include(key);
                } else {
                    String[] parts=n.attr("ref").split(":");
                    if (parts.length!=2) return;
                    int start=address(parts[0]),end=address(parts[1]);
                    include(end);
                    check(end/16384>=start/16384 && end%16384>=start%16384 && merges.size()<10000);
                    long area=(long)(end/16384-start/16384+1)*(end%16384-start%16384+1);
                    check(area<=100000-mergeArea);
                    mergeArea+=(int)area;
                    merges.put(start,end);
                    for(int r=start/16384;r<=end/16384;r++) for(int c=start%16384;c<=end%16384;c++) {
                        check(covered.size()<100000);
                        if (id(r,c)!=start) covered.add(id(r,c));
                    }
                }
            });
            check((long)rows*cols<=500000);
            for (int r=0;r<rows;r+=ROWS) for (int c=0;c<cols;c+=COLS) band(r,c);
        }
        private void include(int key) throws IOException {
            check(key>=0 && key/16384<50000 && key%16384<512);
            rows=Math.max(rows,key/16384+1); cols=Math.max(cols,key%16384+1);
        }
        void band(int r0,int c0) throws IOException {
            int nc=Math.min(COLS,cols-c0),nr=Math.min(ROWS,rows-r0);
            int width=X+CW*Math.max(4,nc)+16;
            Page p=doc.add(width, Math.max(460,Y+RH*Math.max(9,nr)+48),name);
            p.put(canvas->{
                Paint fill=new Paint();
                fill.setColor(0xffe6edf7);
                canvas.drawRect(12,Y-RH,X+CW*nc,Y,fill);
                canvas.drawRect(12,Y,X,Y+RH*nr,fill);
                canvas.drawText(name,16,29,head);
                for(int c=0;c<nc;c++) canvas.drawText(letter(c0+c),X+c*CW+CW/2f-6,Y-10,head);
                Paint edge=new Paint();
                edge.setColor(LINE);edge.setStyle(Paint.Style.STROKE);
                for(int i=0;i<nr;i++) {
                    int y=Y+i*RH;
                    canvas.drawText(Integer.toString(r0+i+1),16,y+21,head);
                    for (int j=0;j<nc;j++) {
                        int k=id(r0+i,c0+j);
                        if (covered.contains(k)) continue;
                        int end=merges.getOrDefault(k,k),x=X+j*CW;
                        int w=CW*Math.min(nc-j,end%16384-c0-j+1),h=RH*Math.min(nr-i,end/16384-r0-i+1);
                        if (canvas.quickReject(x,y,x+w,y+h,Canvas.EdgeType.AA)) continue;
                        canvas.drawRect(x,y,x+w,y+h,edge);
                        String s=values.get(k);
                        if (s!=null) {
                            TextPaint t=i+r0==0?head:ink;
                            String text=s.replace('\n',' ');
                            int len=t.breakText(text,true,w-14,null);
                            if (len<text.length()) text=text.substring(0,Math.max(0,len-1))+"…";
                            canvas.drawText(text,x+7,y+21,t);
                        }
                    }
                }
            });
        }
    }
}
