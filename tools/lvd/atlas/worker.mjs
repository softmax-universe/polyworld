// Publish only objects in the atlas prefix. R2 itself remains private.
export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    const path = url.pathname;
    if (!['GET', 'HEAD'].includes(request.method)) {
      return new Response(null, {status:405, headers:{Allow:'GET, HEAD'}});
    }
    const upgrade = url.hostname === 'lvd.treeform.org' && url.protocol === 'http:';
    const entry = ['/', '/balance', '/balance/index.html'].includes(path);
    if (entry || upgrade) {
      if (upgrade) url.protocol = 'https:';
      if (entry) url.pathname = '/balance/';
      return Response.redirect(url.href, path === '/' ? 302 : 308);
    }
    if (!/^\/balance\/(?:(?:assets|media)\/)?[\w.-]*$/.test(path)) {
      return new Response('Not found', {status:404});
    }
    const name = path.slice('/balance/'.length) || 'index.html';
    const key = name.includes('/') ? 'balance/'+name : 'balance/v2/'+name;
    const head = request.method === 'HEAD';
    const range = request.headers.get('Range');
    const partial = !head && !request.headers.has('If-Range') && range && /^bytes=(?:\d+-\d*|-\d+)$/.test(range);
    let obj;
    try {
      obj = head ? await env.ATLAS.head(key) :
        await env.ATLAS.get(key, partial ? { range: request.headers } : {});
    } catch (e) {
      if (!partial) throw e;
      const full = await env.ATLAS.head(key);
      if (!full) return new Response(null, {status:404});
      const [begin, end] = range.slice(6).split('-');
      if ((begin && +begin >= full.size) || (end && +begin > +end) || (!begin && +end === 0)) {
        return new Response(null, {status:416,headers:{'Content-Range':'bytes */'+full.size}});
      }
      throw e;
    }
    if (!obj) return new Response('Not found', {status:404});
    const headers = new Headers();
    obj.writeHttpMetadata(headers);
    headers.set('ETag',obj.httpEtag);
    headers.set('Accept-Ranges','bytes');
    headers.set('X-Content-Type-Options','nosniff');
    headers.set('Referrer-Policy','strict-origin-when-cross-origin');
    headers.set('Cache-Control',key.endsWith('.html') ? 'no-cache' : 'public, max-age=3600');
    if (request.headers.get('If-None-Match') === obj.httpEtag) {
      if (!head) await obj.body.cancel();
      return new Response(null, {status:304,headers});
    }
    let status = 200;
    let length = obj.size;
    if (partial) {
      const [begin,end] = range.slice(6).split('-');
      const start = begin ? Number(begin) : Math.max(0,obj.size-Number(end));
      const last = begin && end ? Math.min(obj.size-1,Number(end)) : obj.size-1;
      if (start > last) {
        await obj.body.cancel();
        return new Response(null, {status:416,headers:{'Content-Range':'bytes */'+obj.size}});
      }
      length = last-start+1;
      headers.set('Content-Range','bytes '+start+'-'+last+'/'+obj.size);
      status = 206;
    }
    headers.set('Content-Length',String(length));
    return new Response(head?null:obj.body, {status,headers});
  }
};
