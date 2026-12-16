#!/usr/bin/env python3
"""Stellt die von osTicket mitgelieferten Standardtexte in der Datenbank auf Deutsch um.

Liest die Standarddaten (YAML) der englischen Originalversion und des Sprachpakets und ersetzt nur Werte, die noch
genau dem englischen Standardtext entsprechen. Eigene Änderungen werden nie überschrieben. Mehrfaches Ausführen ist unschädlich."""
import argparse, os, subprocess, sys
import yaml

ap = argparse.ArgumentParser()
ap.add_argument('--en', required=True); ap.add_argument('--de', required=True)
ap.add_argument('--prefix', default='ost_'); ap.add_argument('--lang', default='de')
ap.add_argument('--defaults-file', required=True); ap.add_argument('--db', required=True)
ap.add_argument('--dry-run', action='store_true')
a = ap.parse_args()
P = a.prefix
warnings = []


def esc(v):
    if v is None:
        return 'NULL'
    return "'" + str(v).replace('\\', '\\\\').replace("'", "\\'").replace('\0', '') + "'"


def load(base, rel):
    path = os.path.join(base, rel)
    if not os.path.exists(path):
        return None
    try:
        with open(path, encoding='utf-8-sig') as f:
            text = f.read()
        try:
            docs = [d for d in yaml.safe_load_all(text) if d not in (None, '', [], {})]
        except yaml.YAMLError:
            # Sprachpakete sind teils kein gültiges YAML ("- " + Kommentare + "---" + Felder):
            # Kommentarzeilen am Rand und "---" entfernen, dann erneut lesen
            import re
            cleaned = [l for l in text.splitlines()
                       if l.strip() != '---' and not re.match(r'^ {0,2}#', l)]
            docs = [d for d in yaml.safe_load_all('\n'.join(cleaned)) if d not in (None, '', [], {})]
        if not docs:
            return None
        if len(docs) == 1:
            return docs[0]
        if all(isinstance(d, dict) and not isinstance(d, list) for d in docs) and \
                not any(('topic' in d or 'name' in d or 'title' in d or 'id' in d) for d in docs):
            merged = {}
            for d in docs:
                merged.update(d)
            return merged
        out = []                      # mehrere Dokumente = mehrere Einträge
        for d in docs:
            out.extend(d if isinstance(d, list) else [d])
        return out
    except Exception as e:  # defekte Datei überspringen, Rest weiter bearbeiten
        warnings.append('%s: %s' % (rel, str(e).splitlines()[0]))
        return None


stmts = []   # (Kategorie, Tabelle, {Spalte: neuer Wert}, {Bedingung: Wert})


def add(cat, table, sets, where):
    sets = {k: v for k, v in sets.items() if v is not None}
    if sets:
        stmts.append((cat, table, sets, where))


def changed(en, de, key):
    """Neuer Wert nur, wenn er sich vom englischen Standard unterscheidet."""
    ev, dv = (en or {}).get(key), (de or {}).get(key)
    return dv if (dv is not None and dv != ev) else None


def pairs(en_list, de_list, name):
    if not isinstance(en_list, list) or not isinstance(de_list, list):
        return []
    if len(en_list) != len(de_list):
        warnings.append('%s: Anzahl der Einträge unterschiedlich, übersprungen' % name)
        return []
    return list(zip(en_list, de_list))


def by_key(lst, key):
    return {x[key]: x for x in (lst or []) if isinstance(x, dict) and key in x}


def simple_by_id(cat, file, table, idcol, idkey, namecol, namekey, extra=(), extra_where=()):
    en, de = load(a.en, file), load(a.de, file)
    if not en or not de:
        return
    if isinstance(en, dict):   # priority.yaml ist ein Dictionary
        en, de = list(en.values()), [de[k] for k in en.keys() if k in de]
    if not isinstance(en, list) or not isinstance(de, list):
        return
    if len(en) == len(de):
        plist = list(zip(en, de))                      # gleiche Reihenfolge wie im Original
    else:
        d_by = by_key(de, idkey)
        plist = [(e, d_by[e[idkey]]) for e in en if isinstance(e, dict) and e.get(idkey) in d_by]
    for e, d in plist:
        if not isinstance(e, dict) or not isinstance(d, dict) or e.get(namekey) is None:
            continue
        if idkey in e and d.get(idkey) not in (None, e[idkey]):
            continue                                   # Einträge passen nicht zusammen
        where = {namecol: e[namekey]}
        if idkey in e:
            where[idcol] = e[idkey]
        for k in extra_where:
            if k in e:
                where[k] = e[k]
        sets = {namecol: changed(e, d, namekey)}
        for col, key in extra:
            sets[col] = changed(e, d, key)
        add(cat, table, sets, where)


simple_by_id('Hilfethemen', 'help_topic.yaml', P + 'help_topic', 'topic_id', 'topic_id', 'topic', 'topic', [('notes', 'notes')], ['topic_pid'])
simple_by_id('Abteilungen', 'department.yaml', P + 'department', 'id', 'id', 'name', 'name', [('signature', 'signature')])
simple_by_id('Ticket-Status', 'ticket_status.yaml', P + 'ticket_status', 'id', 'id', 'name', 'name')
simple_by_id('Prioritäten', 'priority.yaml', P + 'ticket_priority', 'priority_id', 'priority_id', 'priority_desc', 'priority_desc')
simple_by_id('Service-Level', 'sla.yaml', P + 'sla', 'id', 'id', 'name', 'name', [('notes', 'notes')])
simple_by_id('Warteschlangen', 'queue.yaml', P + 'queue', 'id', 'id', 'title', 'title')

def queue_headings():
    en, de = load(a.en, 'queue.yaml'), load(a.de, 'queue.yaml')
    if not isinstance(en, list) or not isinstance(de, list):
        return
    for n, e in enumerate(en):
        if not isinstance(e, dict) or 'id' not in e:
            continue
        d = next((x for x in de if isinstance(x, dict) and x.get('id') == e['id']), None)
        if d is None and len(en) == len(de) and isinstance(de[n], dict):
            d = de[n]
        if d is None:
            continue
        dcols = {c.get('column_id'): c for c in d.get('columns') or [] if isinstance(c, dict)}
        for c in e.get('columns') or []:
            dc = dcols.get(c.get('column_id'))
            if dc and c.get('heading') and dc.get('heading') and dc['heading'] != c['heading']:
                add('Spaltenüberschriften', P + 'queue_columns', {'heading': dc['heading']},
                    {'queue_id': e['id'], 'column_id': c['column_id'], 'heading': c['heading']})


queue_headings()
simple_by_id('Warteschlangen-Spalten', 'queue_column.yaml', P + 'queue_column', 'id', 'id', 'name', 'name')
simple_by_id('Rollen', 'role.yaml', P + 'role', 'id', 'id', 'name', 'name', [('notes', 'notes')])

# Teams, Antwortvorlagen und Listen haben keine feste ID: nach Reihenfolge zuordnen
for e, d in pairs(load(a.en, 'team.yaml'), load(a.de, 'team.yaml'), 'team.yaml'):
    add('Teams', P + 'team', {'name': changed(e, d, 'name'), 'notes': changed(e, d, 'notes')}, {'name': e.get('name')})
for e, d in pairs(load(a.en, 'templates/premade.yaml'), load(a.de, 'templates/premade.yaml'), 'premade.yaml'):
    add('Antwortvorlagen', P + 'canned_response', {'title': changed(e, d, 'title'), 'response': changed(e, d, 'response'), 'notes': changed(e, d, 'notes')}, {'title': e.get('title')})


def form_updates(cat, e, d, form_where):
    """Formulartitel, Anleitung und Feldbezeichnungen (Felder werden über ihren internen Namen zugeordnet).
    Erst die Felder, dann der Titel – denn die Felder werden über den (noch englischen) Formulartitel gefunden."""
    fw = dict(form_where) if 'id' in form_where else dict(form_where, title=e.get('title'))
    d_fields = {f.get('name'): f for f in (d.get('fields') or []) if isinstance(f, dict)}
    for f in (e.get('fields') or []):
        df = d_fields.get(f.get('name'))
        if not df or not f.get('label'):
            continue
        add(cat, P + 'form_field', {'label': changed(f, df, 'label'), 'hint': changed(f, df, 'hint')},
            {'label': f['label'], 'name': f.get('name'), '@form': fw})
    add(cat, P + 'form', {'title': changed(e, d, 'title'), 'instructions': changed(e, d, 'instructions'), 'notes': changed(e, d, 'notes')},
        dict(form_where, title=e.get('title')))


forms_en, forms_de = load(a.en, 'form.yaml') or [], load(a.de, 'form.yaml') or []
de_forms = by_key(forms_de, 'id')
for e in forms_en:
    if 'id' in e and e['id'] in de_forms:
        form_updates('Formulare', e, de_forms[e['id']], {'id': e['id']})

for e, d in pairs(load(a.en, 'list.yaml'), load(a.de, 'list.yaml'), 'list.yaml'):
    add('Listen', P + 'list', {'name': changed(e, d, 'name'), 'name_plural': changed(e, d, 'name_plural'), 'notes': changed(e, d, 'notes')}, {'name': e.get('name')})
    pe, pd = e.get('properties'), d.get('properties')
    if isinstance(pe, dict) and isinstance(pd, dict) and pe.get('title'):
        form_updates('Listen', pe, pd, {})

# Seitenvorlagen (Startseite, Danke-Seite, Anmeldung ...): nur ändern, wenn Titel UND Text noch dem Standard entsprechen
pdir = os.path.join(a.en, 'templates', 'page')
if os.path.isdir(pdir):
    for fn in sorted(os.listdir(pdir)):
        if not fn.endswith('.yaml'):
            continue
        e, d = load(a.en, 'templates/page/' + fn), load(a.de, 'templates/page/' + fn)
        if not isinstance(e, dict) or not isinstance(d, dict) or not e.get('body'):
            continue
        add('Seiten', P + 'content', {'name': changed(e, d, 'name'), 'body': changed(e, d, 'body')},
            {'type': fn[:-5], 'name': e.get('name'), '@bodytrim': e['body'].strip()})


def where_sql(table, w):
    parts = []
    for k, v in w.items():
        if k == '@form':   # Feld gehört zu einem Formular, das über Titel/ID gefunden wird
            cond = ' AND '.join('%s=%s' % (c, esc(x)) for c, x in v.items()) if v else '1=1'
            parts.append('form_id IN (SELECT id FROM %sform WHERE %s)' % (P, cond))
        elif k == '@bodytrim':
            parts.append('TRIM(body)=%s' % esc(v))
        else:
            parts.append('%s=%s' % (k, esc(v)))
    return ' AND '.join(parts)


sql, order = [], []
for cat, table, sets, where in stmts:
    w = where_sql(table, where)
    if a.dry_run:
        sql.append('SELECT COUNT(*) FROM %s WHERE %s;' % (table, w))
    else:
        sql.append('UPDATE %s SET %s WHERE %s;\nSELECT ROW_COUNT();' % (table, ', '.join('%s=%s' % (c, esc(v)) for c, v in sets.items()), w))
    order.append(cat)

cmd = ['mysql', '--defaults-extra-file=' + a.defaults_file, '--default-character-set=utf8mb4', '-N', '-B', a.db]
res = subprocess.run(cmd, input='\n'.join(sql), capture_output=True, text=True)
if res.returncode != 0:
    sys.stderr.write(res.stderr)
    sys.exit(1)
counts = [int(x) for x in res.stdout.split() if x.lstrip('-').isdigit()]
summary = {}
for cat, n in zip(order, counts):
    summary[cat] = summary.get(cat, 0) + max(n, 0)
word = 'würden umgestellt' if a.dry_run else 'umgestellt'
for cat in sorted(summary):
    print('  %-24s %d %s' % (cat + ':', summary[cat], word))
if not any(summary.values()):
    print('  Nichts zu tun – alle Standardtexte sind bereits angepasst.')
for w in warnings:
    sys.stderr.write('  Hinweis: %s\n' % w)
