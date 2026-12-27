package com.openpane.mini;

import android.graphics.*;
import java.io.*;
import java.nio.*;
import java.util.*;

/** Read polygon-based Office clip art. No native GDI, escapes, scripts or embedded files. */
final class Metafile {
    private final Map<Integer,Integer> brushes=new HashMap<>();
    private final List<Path> paths=new ArrayList<>();
    private final List<Integer> colors=new ArrayList<>();
    private final RectF bounds=new RectF();
    private int fill=Color.WHITE,points;
    private boolean invertY;

    static Bitmap decode(InputStream input) throws IOException {
        ByteArrayOutputStream data=new ByteArrayOutputStream();
        byte[] tmp=new byte[8192];
        int n;
        while((n=input.read(tmp))>0){
            if(data.size()+n>2*1024*1024)return null;
            data.write(tmp,0,n);
        }
        ByteBuffer bytes=ByteBuffer.wrap(data.toByteArray()).order(ByteOrder.LITTLE_ENDIAN);
        try {return new Metafile().render(bytes);}
        catch(BufferUnderflowException|IndexOutOfBoundsException e){return null;}
    }
    private static int rgb(int v){return Color.rgb(v&255,(v>>8)&255,(v>>16)&255);}
    private void select(int id){
        if(brushes.containsKey(id))fill=brushes.get(id);
        else if(id==0x80000005||id==0x8005)fill=0;
        else if(id==0x80000004||id==0x8004)fill=Color.BLACK;
        else if(id==0x80000000||id==0x8000)fill=Color.WHITE;
    }
    private Bitmap render(ByteBuffer src){
        boolean wmf=src.getInt(0)==0x9ac6cdd7;
        if(!wmf&&(src.limit()<88||src.getInt(0)!=1||src.getInt(40)!=0x464d4520))return null;
        int offset=wmf?40:0;
        BitSet used=new BitSet();
        for(int i=0;offset<src.limit()&&i<40000;i++){
            int type=wmf?src.getShort(offset+4)&65535:src.getInt(offset);
            long length=wmf?2L*src.getInt(offset):src.getInt(offset+4);
            if(length<(wmf?6:8)||length>src.limit()-offset)return null;
            ByteBuffer r=src.duplicate();
            r.position(offset);r.limit(offset+(int)length);
            r=r.slice().order(ByteOrder.LITTLE_ENDIAN);
            offset+=length;
            if(wmf){
                if(type==0)break;
                switch(type){
                    case 0x020c: invertY=r.getShort(6)<0;break;
                    case 0x02fa: case 0x02fb: case 0x02fc:
                        int slot=used.nextClearBit(0);
                        used.set(slot);
                        if(type==0x02fc) brushes.put(slot,r.getShort(6)==1?0:rgb(r.getInt(8)));
                        break;
                    case 0x012d: select(r.getShort(6)&65535);break;
                    case 0x01f0:
                        int key=r.getShort(6)&65535;used.clear(key);brushes.remove(key);break;
                    case 0x0324:polygon(r,8,r.getShort(6)&65535,true);break;
                }
            }else{
                if(type==14)break;
                switch(type){
                    case 39: brushes.put(r.getInt(8),r.getInt(12)==1?0:rgb(r.getInt(16)));break;
                    case 37: select(r.getInt(8));break;
                    case 40: brushes.remove(r.getInt(8));break;
                    case 3: case 86:polygon(r,28,r.getInt(24),type==86);break;
                    case 8: case 91:
                        int count=r.getInt(24);
                        if(count<1||count>2048)return null;
                        int pos=32+4*count;
                        for(int j=0;j<count;j++){
                            int size=r.getInt(32+4*j);
                            if(size<0||size>100000)return null;
                            polygon(r,pos,size,type==91);
                            pos+=size*(type==91?4:8);
                        }break;
                }
            }
            if(points>160000||paths.size()>4096)return null;
        }
        if(bounds.isEmpty())return null;
        float scale=900f/Math.max(bounds.width(),bounds.height());
        Bitmap out=Bitmap.createBitmap(Math.max(1,Math.round(bounds.width()*scale)),
                Math.max(1,Math.round(bounds.height()*scale)),Bitmap.Config.ARGB_8888);
        Canvas canvas=new Canvas(out);
        canvas.scale(scale,invertY?-scale:scale);canvas.translate(-bounds.left,invertY?-bounds.bottom:-bounds.top);
        Paint paint=new Paint(Paint.ANTI_ALIAS_FLAG);
        for(int i=0;i<paths.size();i++){paint.setColor(colors.get(i));canvas.drawPath(paths.get(i),paint);}
        return out;
    }
    private void polygon(ByteBuffer b,int from,int n,boolean small){
        if(fill==0||n<3||n>100000||n>(b.limit()-from)/(small?4:8))return;
        points+=n;
        if(points>160000||paths.size()>=4096)return;
        b.position(from);
        Path path=new Path();
        for(int i=0;i<n;i++){
            float x=small?b.getShort():b.getInt(),y=small?b.getShort():b.getInt();
            if(i==0)path.moveTo(x,y);else path.lineTo(x,y);
        }
        path.close();
        RectF rect=new RectF();path.computeBounds(rect,true);bounds.union(rect);
        paths.add(path);colors.add(fill);
    }
}
