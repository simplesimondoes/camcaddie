import re
s = open('LISTING.md').read()
limits = {'Name': 30, 'Subtitle': 30, 'Promotional text': 170, 'Keywords': 100, 'Description': 4000}
for name, cap in limits.items():
    m = re.search(r'## ' + re.escape(name) + r' \(\d+\)\n\n(.*?)(?=\n## )', s, re.S)
    body = m.group(1).strip()
    print(f'{name}: {len(body)}/{cap}', 'OK' if len(body) <= cap else 'TOO LONG')
print('em dashes:', s.count('—'))
