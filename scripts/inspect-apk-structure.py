#!/usr/bin/env python3
"""Structural dump of an APK: zip layout anomalies + APK Signing Block (v2/v3) contents.
Usage: python3 scripts/inspect-apk-structure.py a.apk [b.apk ...]  (no Android SDK needed)"""
import struct,sys,zipfile,collections,hashlib
def scan(p):
    d=open(p,'rb').read()
    print('==',p,len(d))
    e=d.rfind(b'PK\x05\x06')
    (_,disk,cdisk,n1,n,cdsize,cdoff,clen)=struct.unpack('<IHHHHIIH',d[e:e+22])
    print('EOCD at',e,'entries',n,'cdsize',cdsize,'cdoff',cdoff,'comment',clen, 'zip64loc', d.rfind(b'PK\x06\x07')!=-1)
    # sig block
    magic=d[cdoff-16:cdoff]
    print('APK Sig Block magic',magic)
    if magic==b'APK Sig Block 42':
        sz=struct.unpack('<Q',d[cdoff-24:cdoff-16])[0]; start=cdoff-sz-8
        print(' block size',sz,'start',start, 'size-hdr match',struct.unpack('<Q',d[start:start+8])[0]==sz)
        i=start+8
        while i<cdoff-24:
            l,idv=struct.unpack('<QI',d[i:i+12]); print('  pair id=0x%08x len=%d'%(idv,l)); i+=8+l
        sigstart=start
    else: sigstart=cdoff
    i=cdoff; ents=[]; flags=collections.Counter(); meth=collections.Counter(); names=collections.Counter()
    for k in range(n):
        assert d[i:i+4]==b'PK\x01\x02',i
        (vm,vn,fl,cm,mt,md,crc,cs,us,nl,el,cl,dn,ia,ea,lho)=struct.unpack('<HHHHHHIIIHHHHHII',d[i+4:i+46])
        name=d[i+46:i+46+nl]; extra=d[i+46+nl:i+46+nl+el]
        ents.append((lho,name,fl,cm,crc,cs,us,nl,el,extra,vm,ea))
        flags[fl]+=1; meth[cm]+=1; names[name]+=1
        i+=46+nl+el+cl
    print(' cd flags',dict(flags),'methods',dict(meth),'dups',[x for x,c in names.items() if c>1])
    print(' versionMadeBy',collections.Counter(e[10] for e in ents),'extattr',collections.Counter(e[11]>>16 for e in ents).most_common(4))
    nonascii=[e[1] for e in ents if any(b>127 for b in e[1])]; print(' nonascii names',nonascii[:5])
    bad=[e[1] for e in ents if e[1].startswith(b'/') or b'..' in e[1] or b'\\' in e[1] or b'\x00' in e[1]]; print(' bad names',bad)
    ents.sort(); prev=0; gaps=[]; issues=[]
    for (lho,name,fl,cm,crc,cs,us,nl,el,extra,vm,ea) in ents:
        if lho!=prev: gaps.append((name,prev,lho))
        h=d[lho:lho+30]; assert h[:4]==b'PK\x03\x04'
        (lv,lfl,lcm,lmt,lmd,lcrc,lcs,lus,lnl,lel)=struct.unpack('<HHHHHIIIHH',h[4:30])
        lname=d[lho+30:lho+30+lnl]; lextra=d[lho+30+lnl:lho+30+lnl+lel]
        if lname!=name: issues.append(('name',name,lname))
        if lfl!=fl or lcm!=cm: issues.append(('flag/meth',name,fl,lfl,cm,lcm))
        if not (fl&8) and (lcrc,lcs,lus)!=(crc,cs,us): issues.append(('sizes',name))
        dstart=lho+30+lnl+lel
        end=dstart+cs
        if fl&8:
            if d[end:end+4]==b'PK\x07\x08': end+=16
            else: end+=12
        if cm==0 and (name.endswith(b'.so') or name==b'resources.arsc'):
            al=4096 if name.endswith(b'.so') else 4
            if dstart%al: issues.append(('align',name,dstart%al))
        if name in (b'resources.arsc',) or name.endswith(b'.so') or name.startswith(b'META-INF') or name==b'AndroidManifest.xml' or name.endswith(b'.dex'):
            print('  %-60s m=%d fl=%x cs=%d us=%d off=%d dalign4k=%d lextra=%d cextra=%d'%(name.decode(),cm,fl,cs,us,dstart,dstart%4096,lel,el))
        prev=end
    if prev!=sigstart: gaps.append(('END',prev,sigstart))
    print(' gaps',gaps[:10]); print(' issues',issues[:20])
    z=zipfile.ZipFile(p); print(' testzip',z.testzip())
def lp(b,i):
    l=struct.unpack('<I',b[i:i+4])[0]; return b[i+4:i+4+l], i+4+l
def seq(b):
    out=[];i=0
    while i<len(b):
        x,i=lp(b,i); out.append(x)
    return out
ALG={0x101:'RSA-PSS-256',0x102:'RSA-PSS-512',0x103:'RSA-PKCS1-256',0x104:'RSA-PKCS1-512',0x201:'EC-256',0x202:'EC-512',0x301:'DSA-256',0x421:'VERITY-RSA',0x423:'VERITY-EC',0x425:'VERITY-DSA'}
def dump(p):
    d=open(p,'rb').read(); e=d.rfind(b'PK\x05\x06'); cdoff=struct.unpack('<I',d[e+16:e+20])[0]
    sz=struct.unpack('<Q',d[cdoff-24:cdoff-16])[0]; start=cdoff-sz-8; i=start+8
    print('==',p)
    while i<cdoff-24:
        l,idv=struct.unpack('<QI',d[i:i+12]); val=d[i+12:i+8+l]; i+=8+l
        print(' pair 0x%08x'%idv, len(val))
        if idv in (0x7109871a,0xf05368c0):
            signers=seq(lp(val,0)[0])
            print('  signers',len(signers))
            for s in signers:
                j=0; sd,j=lp(s,j)
                if idv==0xf05368c0:
                    minsdk,maxsdk=struct.unpack('<II',s[j:j+8]); j+=8; print('  signer min/max sdk',minsdk,hex(maxsdk))
                sigs,j=lp(s,j); pk,j=lp(s,j)
                k=0; digs,k=lp(sd,k); certs,k=lp(sd,k)
                if idv==0xf05368c0:
                    a,b=struct.unpack('<II',sd[k:k+8]); k+=8; print('  sd min/max',a,hex(b))
                attrs,k=lp(sd,k); print('  trailing sd bytes',len(sd)-k)
                for dg in seq(digs): print('   digest',ALG.get(struct.unpack('<I',dg[:4])[0]),dg[8:].hex())
                for c in seq(certs): print('   cert sha256',hashlib.sha256(c).hexdigest())
                for at in seq(attrs): print('   attr id 0x%08x len %d %s'%(struct.unpack('<I',at[:4])[0],len(at)-4,at[4:].hex()[:40]))
                for sg in seq(sigs): print('   sig',ALG.get(struct.unpack('<I',sg[:4])[0]))
                print('   pk sha256',hashlib.sha256(pk).hexdigest()[:16], len(pk))

def chunked_sha256(p):
    """APK Signature Scheme v2/v3 CHUNKED_SHA256 content digest, computed from scratch."""
    d=open(p,'rb').read(); e=d.rfind(b'PK\x05\x06'); cdoff=struct.unpack('<I',d[e+16:e+20])[0]
    sz=struct.unpack('<Q',d[cdoff-24:cdoff-16])[0]; sb=cdoff-sz-8
    eocd=bytearray(d[e:]); eocd[16:20]=struct.pack('<I',sb)
    digs=[]
    for sec in (d[:sb], d[cdoff:e], bytes(eocd)):
        for i in range(0,len(sec),1<<20):
            c=sec[i:i+(1<<20)]; digs.append(hashlib.sha256(b'\xa5'+struct.pack('<I',len(c))+c).digest())
    return hashlib.sha256(b'\x5a'+struct.pack('<I',len(digs))+b''.join(digs)).hexdigest()

for p in sys.argv[1:]:
    scan(p); dump(p)
    print(' recomputed CHUNKED_SHA256', chunked_sha256(p), '(must equal the digest above)')
