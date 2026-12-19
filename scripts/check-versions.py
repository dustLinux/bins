#!/usr/bin/env python3
import json, os, re, sys, urllib.request

MANIFEST = sys.argv[1] if len(sys.argv) > 1 else 'manifest/tools.json'
GITHUB_TOKEN = os.environ.get('GITHUB_TOKEN') or os.environ.get('GH_TOKEN')

def gh_latest(repo):
    m = re.search(r'github\.com/([^/]+)/([^/]+?)(?:\.git)?$', repo)
    if not m:
        return None
    owner, name = m.group(1), m.group(2)
    for endpoint in [f'https://api.github.com/repos/{owner}/{name}/releases/latest',
                     f'https://api.github.com/repos/{owner}/{name}/tags?per_page=1']:
        req = urllib.request.Request(endpoint, headers={'User-Agent':'bins-version-check'})
        if GITHUB_TOKEN:
            req.add_header('Authorization', f'Bearer {GITHUB_TOKEN}')
        try:
            with urllib.request.urlopen(req, timeout=20) as r:
                data = json.load(r)
            if isinstance(data, dict):
                tag = data.get('tag_name') or data.get('name')
                if tag:
                    return tag
            if isinstance(data, list) and data:
                return data[0].get('name')
        except Exception:
            continue
    return None

def normalize(v):
    if not v: return v
    v = str(v).strip()
    v = re.sub(r'^(release-|jq-|v)', '', v)
    return v

m = json.load(open(MANIFEST))
print('| Tool | Current | Latest (detected) | Source |')
print('|---|---:|---:|---|')
for t in m.get('tools', []):
    name = t['name']
    cur = t.get('version')
    src = t.get('source', {})
    latest = 'unknown'
    if src.get('type') == 'git' and src.get('repo'):
        latest = normalize(gh_latest(src['repo'])) or 'unknown'
    flag = ''
    if latest not in ('unknown', None) and str(cur) not in ('latest','n/a','None'):
        if normalize(latest) != normalize(cur):
            flag = ' **(update?)**'
    print(f"| {name} | {cur} | {latest}{flag} | {src.get('repo') or src.get('url') or src.get('type')} |")
