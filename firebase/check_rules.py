"""Checks firestore.rules with the same REST calls the app makes (app/lib/shopping.dart).

  cd firebase && npx firebase-tools@14 emulators:exec --project demo-rami --only firestore "python3 check_rules.py"
  python3 check_rules.py --live   # the real project; leaves households/testtest2222, delete it in the console

In the emulator the "update" line fails: it reads currentDocument.updateTime in the URL as 0. The real server accepts it.
"""
import json
import sys
import urllib.request as u

LIVE = '--live' in sys.argv
B = ('https://firestore.googleapis.com/v1/projects/rami-sales' if LIVE else 'http://127.0.0.1:8080/v1/projects/demo-rami') + '/databases/(default)/documents'
o = u.build_opener() if LIVE else u.build_opener(u.ProxyHandler({}))
def r(m,p,b=None):
    q=u.Request(B+p,method=m,data=None if b is None else json.dumps(b).encode(),headers={'Content-Type':'application/json'})
    try: x=o.open(q,timeout=15); return x.status,json.loads(x.read() or b'{}')
    except u.HTTPError as e: return e.code,{}
def d(data='[]',v=True,**k):
    f={'data':{'stringValue':data}}
    if v: f['v']={'integerValue':'1'}
    f.update(k); return {'fields':f}
C='/households/testtest2222'; N='?currentDocument.exists=false'
bad=0
def t(name,got,want):
    global bad; ok=got==want; bad+=not ok; print('ok ' if ok else 'BAD',name,got)
t('get missing',r('GET',C)[0],404)
s,j=r('PATCH',C+N,d('[{"id":"a","name":"חלב"}]')); t('create',s,200); ut=j.get('updateTime')
t('create again -> precondition',r('PATCH',C+N,d())[0] in(400,409,412),True)
t('get',r('GET',C)[0],200)
t('update',r('PATCH',C+'?currentDocument.updateTime='+ut,d('[1]'))[0],200)
t('stale update -> precondition',r('PATCH',C+'?currentDocument.updateTime='+ut,d())[0] in(400,409,412),True)
t('list',r('GET','/households')[0],403)
t('query',r('POST',':runQuery',{'structuredQuery':{'from':[{'collectionId':'households'}]}})[0],403)
t('delete',r('DELETE',C)[0],403)
t('other collection read',r('GET','/x/y')[0],403)
t('other collection write',r('PATCH','/x/y',d())[0],403)
t('subcollection',r('PATCH',C+'/a/b',d())[0],403)
for c in('short','abcdefgh234l','ABCDEFGH2345','abcdefgh23456'): t('bad code '+c,r('PATCH','/households/'+c,d())[0],403)
t('extra field',r('PATCH',C,d(z={'stringValue':'x'}))[0],403)
t('data not string',r('PATCH',C,{'fields':{'data':{'integerValue':'1'},'v':{'integerValue':'1'}}})[0],403)
t('missing v',r('PATCH',C,d(v=False))[0],403)
t('too big',r('PATCH',C,d('x'*200000))[0],403)
t('hebrew 199,000 chars ok',r('PATCH',C,d('א'*199000))[0],200)
raise SystemExit(bad)
