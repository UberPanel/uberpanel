#!/usr/bin/env python3
"""Verify disposable smoke-fixture application logins: APP PREFIX (never production)."""
import requests,re,sys,socket,time
from urllib.parse import urljoin,urlparse
from html.parser import HTMLParser
class Forms(HTMLParser):
 def __init__(self):super().__init__();self.forms=[];self.form=None
 def handle_starttag(self,tag,attrs):
  attrs=dict(attrs)
  if tag=='form':self.form={'action':attrs.get('action',''),'fields':{}};self.forms.append(self.form)
  if tag=='input' and self.form is not None and attrs.get('name'):self.form['fields'][attrs['name']]=attrs.get('value','')
 def handle_endtag(self,tag):
  if tag=='form':self.form=None
original_dns=socket.getaddrinfo
socket.getaddrinfo=lambda host,*args,**kwargs:original_dns('127.0.0.1' if host=='smoke.test' else host,*args,**kwargs)
s=requests.Session();s.trust_env=False
def request(method,url,**kwargs):
 for _ in range(10):
  parts=urlparse(url);assert parts.hostname in ('smoke.test','127.0.0.1')
  network=url
  r=s.request(method,network,headers={'Host':'smoke.test'},allow_redirects=False,timeout=60,**kwargs)
  if r.status_code not in (301,302,303,307,308):return r,url
  url=urljoin(url,r.headers['Location'])
  if r.status_code in (301,302,303):method='GET';kwargs.pop('data',None)
 raise AssertionError('redirect loop')
app,prefix=sys.argv[1:]
assert app in ('phpbb','silverstripe') and re.fullmatch('[a-z][a-z0-9]{0,7}',prefix)
root='http://smoke.test/'+prefix+'-'+app+'/'
r,url=request('GET',root);assert r.status_code==200
if app=='phpbb':
 r,url=request('GET',urljoin(url,'ucp.php?mode=login'))
 parser=Forms();parser.feed(r.text);form=next(f for f in parser.forms if 'username'in f['fields'] and 'password'in f['fields'])
 time.sleep(1.1) # phpBB rejects form keys submitted in their creation second.
 data=form['fields'];data.update(username='appadmin',password='App-Test-2026x',login='Login')
 r,url=request('POST',urljoin(url,form['action']),data=data)
 if not ('Logout'in r.text or 'Log out'in r.text):
  for error in re.findall(r'<(?:div|p)[^>]*class="[^"]*error[^"]*"[^>]*>(.*?)</(?:div|p)>',r.text,re.S):
   print(re.sub('<[^>]+>',' ',error).strip())
 assert r.status_code==200 and ('Logout'in r.text or 'Log out'in r.text) and 'appadmin'in r.text,('phpBB login',r.status_code)
elif app=='silverstripe':
 r,url=request('GET',urljoin(url,'Security/login'))
 parser=Forms();parser.feed(r.text);form=next(f for f in parser.forms if 'Email'in f['fields'] and 'Password'in f['fields'])
 data=form['fields'];data.update(Email='admin@smoke.test',Password='App-Test-2026x',action_dologin='Log in')
 r,url=request('POST',urljoin(url,form['action']),data=data)
 # Login success leaves the authenticator and grants the protected CMS area.
 r,url=request('GET',root+'public/admin/')
 assert r.status_code==200 and 'Security/login' not in url and 'cms-container'in r.text,('Silverstripe admin login',r.status_code,urlparse(url).path)
print('PASS '+app+' administrator login with requested credentials')
