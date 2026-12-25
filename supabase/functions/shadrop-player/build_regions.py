"""Refresh SHADROP country ranges from a DB-IP Country Lite CSV.gz."""
import csv, gzip, ipaddress, json, pathlib, sys
source = pathlib.Path(sys.argv[1])
ranges = {4: [], 6: []}
with gzip.open(source, 'rt') as stream:
    for start, end, country in csv.reader(stream):
        if country in ('FR','JP','AU'):
            a,b = ipaddress.ip_address(start), ipaddress.ip_address(end)
            ranges[a.version].append([a.packed.hex(), b.packed.hex()])
with open(sys.argv[2], 'w', encoding='utf8') as out:
    print('// FR, JP, AU extracted from',source.name,'by DB-IP (https://db-ip.com) CC BY 4.0 https://creativecommons.org/licenses/by/4.0/',file=out)
    for v,rows in ranges.items():
        rows.sort()
        assert len(rows)>100
        print(v,len(rows))
        import base64
        data = ''.join(a+b for a,b in rows).encode()
        packed = base64.b64encode(gzip.compress(data,mtime=0)).decode()
        print(f'export const v{v} = await unpack("{packed}")',file=out)
    print("""async function unpack(input:string){
 const bytes=Uint8Array.from(atob(input),c=>c.charCodeAt(0))
 return new Response(new Blob([bytes]).stream().pipeThrough(new DecompressionStream("gzip"))).text()
}""",file=out)