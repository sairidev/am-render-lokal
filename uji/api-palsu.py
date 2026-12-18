#!/usr/bin/env python3
"""API SairiHost palsu untuk uji ujung agen (am-agen.jar) tanpa server sungguhan.

  python3 uji/api-palsu.py --keluar DIR [--port 0] [--batal]

Rute sama dengan API asli (amplop {status, result} / {status:false, message}):
  POST /api/am/perangkat/sambung  kode "UJI" -> token
  GET  /api/am/perangkat/kerja    job A (lalu B kalau --batal), sesudah video terakhir diterima -> 401
  GET  /api/am/perangkat/berkas   zip adegan uji (uji/adegan.xml + uji/m/kotak.png + info.json)
  POST /api/am/perangkat/kabar    dicatat; --batal: kabar pertama job A dijawab batal
  POST /api/am/perangkat/video    bagian disambung jadi DIR/video-<job>.mp4
Berkas DIR/dihapus ada = perangkat dihapus dari panel: semua rute bertoken menjawab 401 (sambung baru menghapusnya).
Mencetak "PORT <n>" lalu menulis catatan ke DIR/catatan.json setiap ada kejadian.
"""
import argparse
import http.server
import io
import json
import os
import socketserver
import threading
import urllib.parse
import zipfile

AKAR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TOKEN = 'a' * 64
JOB_A, JOB_B = 'aaaaaaaaaaaaaaaaaaaa', 'bbbbbbbbbbbbbbbbbbbb'

p = argparse.ArgumentParser()
p.add_argument('--keluar', required=True)
p.add_argument('--port', type=int, default=0)
p.add_argument('--batal', action='store_true')
opsi = p.parse_args()
os.makedirs(opsi.keluar, exist_ok=True)

kunci = threading.Lock()
catatan = {'kabar': [], 'video': [], 'diberikan': [], 'sambung': 0}
antrean = [JOB_A, JOB_B] if opsi.batal else [JOB_A]
selesai = set()
dibatalkan = set()
bagian = {}


def simpan():
    with open(os.path.join(opsi.keluar, 'catatan.json.tmp'), 'w') as f:
        json.dump(catatan, f)
    os.replace(os.path.join(opsi.keluar, 'catatan.json.tmp'), os.path.join(opsi.keluar, 'catatan.json'))


def zip_kerja():
    b = io.BytesIO()
    with zipfile.ZipFile(b, 'w') as z:
        z.write(os.path.join(AKAR, 'uji', 'adegan.xml'), 'adegan.xml')
        z.write(os.path.join(AKAR, 'uji', 'm', 'kotak.png'), 'm/kotak.png')
        z.writestr('info.json', json.dumps({'lebar': 720, 'tinggi': 1280, 'fps': 30, 'frame': 30, 'durasi_ms': 1000}))
    return b.getvalue()


ZIP = zip_kerja()


class Penangan(http.server.BaseHTTPRequestHandler):
    def log_message(self, fmt, *args):
        pass

    def kirim(self, status, isi=None):
        b = json.dumps({'status': True, 'result': isi} if status == 200 else {'status': False, 'message': isi}).encode() if status != 204 else b''
        self.send_response(status)
        self.send_header('Content-Type', 'application/json')
        self.send_header('Content-Length', str(len(b)))
        self.end_headers()
        self.wfile.write(b)

    def body(self):
        n = int(self.headers.get('Content-Length') or 0)
        return self.rfile.read(n) if n else b''

    def tangani(self):
        u = urllib.parse.urlsplit(self.path)
        q = dict(urllib.parse.parse_qsl(u.query))
        b = self.body() if self.command == 'POST' else b''
        if u.path == '/api/am/perangkat/sambung':
            d = json.loads(b or b'{}')
            if d.get('kode') != 'UJI':
                return self.kirim(403, 'Kode salah atau sudah diganti')
            with kunci:
                catatan['sambung'] += 1
                simpan()
            if os.path.exists(os.path.join(opsi.keluar, 'dihapus')):
                os.remove(os.path.join(opsi.keluar, 'dihapus'))
            return self.kirim(200, {'token': TOKEN, 'id': 'dev1'})
        if self.headers.get('X-Perangkat') != TOKEN or os.path.exists(os.path.join(opsi.keluar, 'dihapus')):
            return self.kirim(401, 'Perangkat ini sudah tidak tersambung. Sambungkan ulang dari panel.')
        with kunci:
            if u.path == '/api/am/perangkat/kerja':
                sisa = [j for j in antrean if j not in selesai and j not in dibatalkan]
                if not sisa:
                    return self.kirim(401, 'Perangkat ini sudah tidak tersambung. Sambungkan ulang dari panel.')
                catatan['diberikan'].append(sisa[0])
                simpan()
                return self.kirim(200, {'job': sisa[0], 'judul': 'uji ' + sisa[0][0], 'frame': 30, 'durasi_ms': 1000,
                                        'berkas': f'/api/am/perangkat/berkas?job={sisa[0]}'})
            if u.path == '/api/am/perangkat/berkas':
                self.send_response(200)
                self.send_header('Content-Type', 'application/zip')
                self.send_header('Content-Length', str(len(ZIP)))
                self.end_headers()
                self.wfile.write(ZIP)
                return
            if u.path == '/api/am/perangkat/kabar':
                d = json.loads(b or b'{}')
                catatan['kabar'].append(d)
                batal = d.get('job') in dibatalkan or d.get('job') in selesai
                if d.get('gagal'):
                    # seperti API asli: job gagal keluar dari antrean, tidak diberikan lagi
                    selesai.add(d.get('job'))
                    catatan.setdefault('gagal', []).append(d)
                    batal = True
                if opsi.batal and d.get('job') == JOB_A and not d.get('gagal'):
                    dibatalkan.add(JOB_A)
                    batal = True
                simpan()
                return self.kirim(200, {'batal': batal})
            if u.path == '/api/am/perangkat/video':
                job, ke, dari = q.get('job'), int(q.get('ke', -1)), int(q.get('dari', 0))
                if job in dibatalkan:
                    return self.kirim(409, 'Render ini bukan milik perangkat ini lagi')
                if ke != bagian.get(job, 0):
                    return self.kirim(409, f'Bagian {ke} datang sebelum bagian {bagian.get(job, 0)}')
                with open(os.path.join(opsi.keluar, f'video-{job}.mp4'), 'ab' if ke else 'wb') as f:
                    f.write(b)
                bagian[job] = ke + 1
                if bagian[job] == dari:
                    selesai.add(job)
                    catatan['video'].append(job)
                simpan()
                return self.kirim(200, {'diterima': bagian[job]})
        self.kirim(404, 'tidak ada')

    def do_GET(self):
        self.tangani()

    def do_POST(self):
        self.tangani()


class Server(socketserver.ThreadingMixIn, http.server.HTTPServer):
    daemon_threads = True


srv = Server(('127.0.0.1', opsi.port), Penangan)
simpan()
print(f'PORT {srv.server_address[1]}', flush=True)
srv.serve_forever()
