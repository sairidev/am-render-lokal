import java.io.*;
import java.net.InetAddress;
import java.net.URI;
import java.net.URLEncoder;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.nio.charset.StandardCharsets;
import java.nio.file.*;
import java.nio.file.attribute.PosixFilePermissions;
import java.time.Duration;
import java.time.LocalDateTime;
import java.time.format.DateTimeFormatter;
import java.util.*;
import java.util.concurrent.*;
import java.util.concurrent.atomic.*;
import java.util.zip.ZipEntry;
import java.util.zip.ZipInputStream;

/**
 * Agen render Alight Motion di perangkat pengguna (HP Termux / PC) untuk SairiHost.
 * Mengambil job dari API SairiHost, merender dengan AbsentMotion (Apache-2.0) lewat AmRender,
 * lalu mengirim videonya. Tanpa dependensi selain JDK 21.
 *
 *   java -jar am-agen.jar sambung KODE [--api URL] [--nama NAMA]
 *   java -jar am-agen.jar jalan
 *   java -jar am-agen.jar status
 *
 * Letak berkas (AKAR = folder am-agen.jar, atau env AM_AKAR):
 *   AKAR/AbsentMotion/...  bundel AbsentMotion (folder app = folder yang berisi skiko-awt-*.jar)
 *   AKAR/jre/bin/java      JRE (cadangan: runtime bundel, lalu java di PATH)
 *   AKAR/kelas/            AmRender.class
 *   AKAR/ffmpeg/bin/ffmpeg ffmpeg (cadangan: ffmpeg di PATH)
 * Data agen: ~/.am-render (env AM_RUMAH): agen.json, status.json, log.txt, kerja/.
 */
public class AmAgen {
    static final String VERSI = "0.2.1";
    static final String API_BAWAAN = "https://api.sairihost.com";
    static final int BAGIAN = 8 << 20;
    static final int KABAR_DETIK = 15;
    static final int KELUAR_DIHAPUS = 3;
    static final boolean WINDOWS = System.getProperty("os.name", "").toLowerCase(Locale.ROOT).startsWith("windows");

    static Path RUMAH;
    static Path AKAR;
    static final HttpClient HTTP = HttpClient.newBuilder().connectTimeout(Duration.ofSeconds(20))
            .followRedirects(HttpClient.Redirect.NORMAL).build();

    // ─── fungsi murni (diuji UjiAgen) ────────────────────────────────────────────────
    /** Potongan frame [a, z) dengan ukuran sama seperti layanan Jakarta: max(6, min(24, frame / (proses*4))). */
    static List<int[]> potongan(int frame, int proses) {
        int ukuran = Math.max(6, Math.min(24, frame / Math.max(1, proses * 4)));
        List<int[]> hasil = new ArrayList<>();
        for (int a = 0; a < frame; a += ukuran) hasil.add(new int[]{a, Math.min(frame, a + ukuran)});
        return hasil;
    }

    /** Proses render paralel: 1 per core, tiap proses butuh ~512 MB, sisakan 1 GB untuk sistem. */
    static int jumlahProses(int core, long ramMB) {
        return (int) Math.max(1, Math.min(core, (ramMB - 1024) / 512));
    }

    /** 0..90 untuk render (sisanya gabung + unggah). */
    static int persen(int selesai, int frame) {
        return frame <= 0 ? 0 : 90 * selesai / frame;
    }

    /** Nama entri zip yang aman diekstrak: relatif, tanpa "..", tanpa huruf drive. */
    static boolean namaAman(String n) {
        if (n == null || n.isEmpty() || n.startsWith("/") || n.startsWith("\\") || n.contains(":")) return false;
        for (String bagian : n.split("[/\\\\]")) if (bagian.equals("..")) return false;
        return true;
    }

    // ─── JSON kecil (objek, larik, string, angka, bool, null) ─────────────────────────
    static final class Json {
        private final String s;
        private int i;

        private Json(String s) { this.s = s; }

        static Object baca(String teks) {
            Json j = new Json(teks);
            j.spasi();
            Object v = j.nilai();
            j.spasi();
            if (j.i != j.s.length()) throw new IllegalArgumentException("JSON: sisa teks di " + j.i);
            return v;
        }

        private void spasi() { while (i < s.length() && Character.isWhitespace(s.charAt(i))) i++; }

        private Object nilai() {
            if (i >= s.length()) throw new IllegalArgumentException("JSON terpotong");
            char c = s.charAt(i);
            if (c == '{') {
                Map<String, Object> m = new LinkedHashMap<>();
                i++; spasi();
                if (s.charAt(i) == '}') { i++; return m; }
                for (;;) {
                    spasi();
                    String k = (String) nilai();
                    spasi(); harap(':'); spasi();
                    m.put(k, nilai());
                    spasi();
                    if (s.charAt(i) == ',') { i++; continue; }
                    harap('}');
                    return m;
                }
            }
            if (c == '[') {
                List<Object> l = new ArrayList<>();
                i++; spasi();
                if (s.charAt(i) == ']') { i++; return l; }
                for (;;) {
                    spasi();
                    l.add(nilai());
                    spasi();
                    if (s.charAt(i) == ',') { i++; continue; }
                    harap(']');
                    return l;
                }
            }
            if (c == '"') {
                StringBuilder b = new StringBuilder();
                i++;
                for (;;) {
                    char d = s.charAt(i++);
                    if (d == '"') return b.toString();
                    if (d != '\\') { b.append(d); continue; }
                    char e = s.charAt(i++);
                    switch (e) {
                        case 'n' -> b.append('\n');
                        case 't' -> b.append('\t');
                        case 'r' -> b.append('\r');
                        case 'b' -> b.append('\b');
                        case 'f' -> b.append('\f');
                        case 'u' -> { b.append((char) Integer.parseInt(s.substring(i, i + 4), 16)); i += 4; }
                        default -> b.append(e);
                    }
                }
            }
            if (s.startsWith("true", i)) { i += 4; return Boolean.TRUE; }
            if (s.startsWith("false", i)) { i += 5; return Boolean.FALSE; }
            if (s.startsWith("null", i)) { i += 4; return null; }
            int a = i;
            while (i < s.length() && "+-0123456789.eE".indexOf(s.charAt(i)) >= 0) i++;
            if (a == i) throw new IllegalArgumentException("JSON: karakter tak terduga di " + i);
            String n = s.substring(a, i);
            return n.contains(".") || n.contains("e") || n.contains("E") ? (Object) Double.parseDouble(n) : (Object) Long.parseLong(n);
        }

        private void harap(char c) {
            if (i >= s.length() || s.charAt(i) != c) throw new IllegalArgumentException("JSON: harap '" + c + "' di " + i);
            i++;
        }

        static String tulis(Object v) {
            if (v == null) return "null";
            if (v instanceof String t) {
                StringBuilder b = new StringBuilder("\"");
                for (char c : t.toCharArray()) {
                    switch (c) {
                        case '"' -> b.append("\\\"");
                        case '\\' -> b.append("\\\\");
                        case '\n' -> b.append("\\n");
                        case '\r' -> b.append("\\r");
                        case '\t' -> b.append("\\t");
                        default -> { if (c < 0x20) b.append(String.format("\\u%04x", (int) c)); else b.append(c); }
                    }
                }
                return b.append('"').toString();
            }
            if (v instanceof Map<?, ?> m) {
                StringJoiner j = new StringJoiner(",", "{", "}");
                for (Map.Entry<?, ?> e : m.entrySet()) j.add(tulis(String.valueOf(e.getKey())) + ":" + tulis(e.getValue()));
                return j.toString();
            }
            if (v instanceof Collection<?> c) {
                StringJoiner j = new StringJoiner(",", "[", "]");
                for (Object o : c) j.add(tulis(o));
                return j.toString();
            }
            if (v instanceof Double d && (d.isNaN() || d.isInfinite())) return "null";
            return String.valueOf(v);
        }
    }

    static String teks(Map<?, ?> m, String k) { Object v = m.get(k); return v == null ? null : String.valueOf(v); }
    static long angka(Map<?, ?> m, String k) { Object v = m.get(k); return v instanceof Number n ? n.longValue() : 0; }

    // ─── log ──────────────────────────────────────────────────────────────────────
    static synchronized void log(String pesan) {
        String baris = LocalDateTime.now().format(DateTimeFormatter.ofPattern("yyyy-MM-dd HH:mm:ss")) + " " + pesan;
        System.out.println(baris);
        try {
            Path f = RUMAH.resolve("log.txt");
            if (Files.exists(f) && Files.size(f) > (1 << 20)) Files.move(f, RUMAH.resolve("log-lama.txt"), StandardCopyOption.REPLACE_EXISTING);
            Files.writeString(f, baris + System.lineSeparator(), StandardCharsets.UTF_8, StandardOpenOption.CREATE, StandardOpenOption.APPEND);
        } catch (IOException ignored) {
        }
    }

    // ─── API ──────────────────────────────────────────────────────────────────────
    static final class Jawab {
        final int status;
        final Map<String, Object> isi;

        Jawab(int status, Map<String, Object> isi) { this.status = status; this.isi = isi; }

        @SuppressWarnings("unchecked")
        Map<String, Object> hasil() { Object r = isi.get("result"); return r instanceof Map ? (Map<String, Object>) r : Map.of(); }

        String pesan() { Object m = isi.get("message"); return m == null ? "API menjawab " + status : String.valueOf(m); }
    }

    static final class Dihapus extends RuntimeException {
        Dihapus(String m) { super(m); }
    }

    static Map<String, Object> konfig;

    @SuppressWarnings("unchecked")
    static Jawab minta(String metode, String path, HttpRequest.BodyPublisher body, String jenis, Duration batas) throws IOException, InterruptedException {
        HttpRequest.Builder b = HttpRequest.newBuilder(URI.create(teks(konfig, "api") + path)).timeout(batas)
                .header("User-Agent", "am-agen/" + VERSI).method(metode, body == null ? HttpRequest.BodyPublishers.noBody() : body);
        if (konfig.get("token") != null) b.header("X-Perangkat", teks(konfig, "token"));
        if (jenis != null) b.header("Content-Type", jenis);
        HttpResponse<String> r = HTTP.send(b.build(), HttpResponse.BodyHandlers.ofString());
        Map<String, Object> isi = Map.of();
        try {
            Object o = r.body().isBlank() ? null : Json.baca(r.body());
            if (o instanceof Map) isi = (Map<String, Object>) o;
        } catch (RuntimeException ignored) {
        }
        Jawab j = new Jawab(r.statusCode(), isi);
        if (r.statusCode() == 401 && konfig.get("token") != null) throw new Dihapus(j.pesan());
        return j;
    }

    static Jawab mintaJson(String metode, String path, Object isi, Duration batas) throws IOException, InterruptedException {
        return minta(metode, path, HttpRequest.BodyPublishers.ofString(Json.tulis(isi)), "application/json", batas);
    }

    // ─── letak berkas ─────────────────────────────────────────────────────────────
    static Path akar() {
        String e = System.getenv("AM_AKAR");
        if (e != null && !e.isBlank()) return Paths.get(e).toAbsolutePath();
        try {
            Path p = Paths.get(AmAgen.class.getProtectionDomain().getCodeSource().getLocation().toURI());
            return (Files.isRegularFile(p) ? p.getParent() : p).toAbsolutePath();
        } catch (Exception ex) {
            return Paths.get("").toAbsolutePath();
        }
    }

    static Path folderApp() throws IOException {
        Path am = AKAR.resolve("AbsentMotion");
        if (!Files.isDirectory(am)) throw new IOException("Bundel AbsentMotion tidak ada di " + am + " (pasang ulang)");
        try (var s = Files.walk(am.toRealPath(), 8, FileVisitOption.FOLLOW_LINKS)) {
            return s.filter(p -> p.getFileName().toString().startsWith("skiko-awt-") && p.toString().endsWith(".jar"))
                    .findFirst().orElseThrow(() -> new IOException("skiko-awt-*.jar tidak ditemukan di " + am)).getParent();
        }
    }

    static String java() {
        String exe = WINDOWS ? "java.exe" : "java";
        // bundel x64/Windows resmi memakai runtime jpackage tanpa bin/java: jatuh ke Java milik agen (jre-agen)
        for (Path p : List.of(AKAR.resolve("jre/bin/" + exe), AKAR.resolve("AbsentMotion/lib/runtime/bin/" + exe), AKAR.resolve("jre-agen/bin/" + exe)))
            if (Files.isExecutable(p)) return p.toString();
        return "java";
    }

    static String ffmpeg() {
        Path p = AKAR.resolve(WINDOWS ? "ffmpeg/bin/ffmpeg.exe" : "ffmpeg/bin/ffmpeg");
        return Files.isExecutable(p) ? p.toString() : "ffmpeg";
    }

    static long ramMB() {
        try {
            var os = (com.sun.management.OperatingSystemMXBean) java.lang.management.ManagementFactory.getOperatingSystemMXBean();
            return os.getTotalMemorySize() >> 20;
        } catch (Throwable t) {
            return 2048;
        }
    }

    // ─── perintah ─────────────────────────────────────────────────────────────────
    /** Folder data agen: AM_RUMAH, kalau kosong %LOCALAPPDATA%\am-render (Windows) atau ~/.am-render. */
    static Path rumahBawaan(String amRumah, String localAppData, String home, boolean windows) {
        if (amRumah != null && !amRumah.isBlank()) return Paths.get(amRumah);
        if (windows && localAppData != null && !localAppData.isBlank()) return Paths.get(localAppData, "am-render");
        return Paths.get(home, ".am-render");
    }

    public static void main(String[] a) throws Exception {
        RUMAH = rumahBawaan(System.getenv("AM_RUMAH"), System.getenv("LOCALAPPDATA"), System.getProperty("user.home"), WINDOWS).toAbsolutePath();
        Files.createDirectories(RUMAH);
        AKAR = akar();
        String cmd = a.length > 0 ? a[0] : "";
        switch (cmd) {
            case "sambung" -> System.exit(sambung(a));
            case "jalan" -> System.exit(jalan());
            case "status" -> System.exit(status());
            case "cek" -> System.exit(cek());
            case "versi" -> System.out.println("am-agen " + VERSI);
            default -> {
                System.out.println("Pakai: am-agen sambung KODE [--api URL] [--nama NAMA] | jalan | status | cek | versi");
                System.exit(2);
            }
        }
    }

    static String nilaiOpsi(String[] a, String nama) {
        for (int i = 0; i < a.length - 1; i++) if (a[i].equals(nama)) return a[i + 1];
        return null;
    }

    static String namaPerangkat() {
        String e = System.getenv("AM_NAMA");
        if (e != null && !e.isBlank()) return e.trim();
        try {
            String h = InetAddress.getLocalHost().getHostName();
            if (h != null && !h.isBlank() && !h.equals("localhost")) return h;
        } catch (Exception ignored) {
        }
        return System.getenv("PREFIX") != null || System.getenv("ANDROID_ROOT") != null || Files.exists(Paths.get("/system/build.prop"))
                ? "HP Android" : System.getProperty("os.name");
    }

    static void simpanKonfig() throws IOException {
        Path f = RUMAH.resolve("agen.json"), t = RUMAH.resolve("agen.json.tmp");
        Files.writeString(t, Json.tulis(konfig), StandardCharsets.UTF_8);
        try {
            Files.setPosixFilePermissions(t, PosixFilePermissions.fromString("rw-------"));
        } catch (UnsupportedOperationException ignored) {
        }
        Files.move(t, f, StandardCopyOption.REPLACE_EXISTING, StandardCopyOption.ATOMIC_MOVE);
    }

    @SuppressWarnings("unchecked")
    static boolean muatKonfig() {
        try {
            konfig = new LinkedHashMap<>((Map<String, Object>) Json.baca(Files.readString(RUMAH.resolve("agen.json"))));
            return konfig.get("token") != null && konfig.get("api") != null;
        } catch (Exception e) {
            return false;
        }
    }

    static int sambung(String[] a) throws Exception {
        if (a.length < 2 || a[1].startsWith("--")) {
            System.out.println("Pakai: am-agen sambung KODE [--api URL] [--nama NAMA]");
            return 2;
        }
        String api = Objects.requireNonNullElse(nilaiOpsi(a, "--api"), System.getenv().getOrDefault("AM_API", API_BAWAAN)).replaceAll("/+$", "");
        String nama = Objects.requireNonNullElse(nilaiOpsi(a, "--nama"), namaPerangkat());
        konfig = new LinkedHashMap<>(Map.of("api", api));
        Map<String, Object> isi = new LinkedHashMap<>();
        isi.put("kode", a[1].trim());
        isi.put("nama", nama);
        isi.put("core", Runtime.getRuntime().availableProcessors());
        isi.put("sistem", System.getProperty("os.name") + " " + System.getProperty("os.arch"));
        Jawab j = mintaJson("POST", "/api/am/perangkat/sambung", isi, Duration.ofSeconds(30));
        if (j.status != 200) {
            System.out.println("GAGAL: " + j.pesan());
            return 1;
        }
        konfig.put("token", teks(j.hasil(), "token"));
        konfig.put("id", teks(j.hasil(), "id"));
        konfig.put("nama", nama);
        simpanKonfig();
        System.out.println("Tersambung sebagai " + nama);
        return 0;
    }

    /**
     * Apakah sambungan di agen.json masih berlaku di server? Tanpa efek samping: kabar untuk job yang tidak ada
     * dijawab {batal:true} kalau token sah, 401 kalau perangkat sudah dihapus / kode diganti.
     * Keluar: 0 sah, 1 belum tersambung, 3 dihapus, 4 server tidak terjangkau / jawaban lain.
     */
    static int cek() throws InterruptedException {
        if (!muatKonfig()) {
            System.out.println("Belum tersambung.");
            return 1;
        }
        try {
            Jawab j = mintaJson("POST", "/api/am/perangkat/kabar", Map.of("job", "0".repeat(20)), Duration.ofSeconds(20));
            if (j.status == 200) {
                System.out.println("Tersambung sebagai " + teks(konfig, "nama"));
                return 0;
            }
            System.out.println("Server menjawab " + j.status + ": " + j.pesan());
            return 4;
        } catch (Dihapus e) {
            System.out.println("DIHAPUS: " + e.getMessage());
            return KELUAR_DIHAPUS;
        } catch (IOException e) {
            System.out.println("Tidak bisa menghubungi server (" + e.getClass().getSimpleName() + ")");
            return 4;
        }
    }

    static int status() throws IOException {
        if (!muatKonfig()) {
            System.out.println("Belum tersambung. Jalankan perintah pasang dari panel.");
            return 1;
        }
        System.out.println("Perangkat: " + teks(konfig, "nama") + " (" + teks(konfig, "api") + ")");
        Path s = RUMAH.resolve("status.json");
        if (!Files.exists(s)) {
            System.out.println("Agen belum pernah jalan.");
            return 0;
        }
        try {
            Map<?, ?> m = (Map<?, ?>) Json.baca(Files.readString(s));
            long umur = (System.currentTimeMillis() - angka(m, "waktu")) / 1000;
            boolean hidup = umur < 60;
            System.out.println(hidup ? "Agen jalan dan tersambung." : "Agen tidak jalan (kabar terakhir " + umur + " detik lalu).");
            if (hidup && m.get("job") != null) System.out.println("Sedang merender: " + teks(m, "judul") + " " + angka(m, "persen") + "%");
            else if (hidup) System.out.println("Menunggu render.");
        } catch (RuntimeException e) {
            System.out.println("status.json rusak");
        }
        return 0;
    }

    static void tulisStatus(String job, String judul, int persen) {
        Map<String, Object> m = new LinkedHashMap<>();
        m.put("waktu", System.currentTimeMillis());
        m.put("job", job);
        m.put("judul", judul);
        m.put("persen", persen);
        try {
            Path t = RUMAH.resolve("status.json.tmp");
            Files.writeString(t, Json.tulis(m));
            Files.move(t, RUMAH.resolve("status.json"), StandardCopyOption.REPLACE_EXISTING);
        } catch (IOException ignored) {
        }
    }

    static int jalan() throws Exception {
        if (!muatKonfig()) {
            log("Belum tersambung. Jalankan perintah pasang dari panel dulu.");
            return 1;
        }
        log("am-agen " + VERSI + " jalan sebagai " + teks(konfig, "nama") + " (" + Runtime.getRuntime().availableProcessors() + " core, " + ramMB() + " MB RAM)");
        bersihkanSisa();
        int jeda = 0;
        for (;;) {
            try {
                tulisStatus(null, null, 0);
                Jawab j = minta("GET", "/api/am/perangkat/kerja", null, null, Duration.ofSeconds(60));
                jeda = 0;
                if (j.status == 204) continue;
                if (j.status != 200) {
                    log("Server menjawab " + j.status + ": " + j.pesan());
                    Thread.sleep(10_000);
                    continue;
                }
                kerjakan(j.hasil());
            } catch (Dihapus e) {
                log("Berhenti: " + e.getMessage());
                tulisStatus(null, null, 0);
                return KELUAR_DIHAPUS;
            } catch (IOException e) {
                jeda = Math.min(60, Math.max(5, jeda * 2));
                log("Tidak bisa menghubungi server (" + e.getClass().getSimpleName() + "), coba lagi " + jeda + " detik lagi");
                Thread.sleep(jeda * 1000L);
            }
        }
    }

    static void bersihkanSisa() {
        hapusFolder(RUMAH.resolve("kerja"));
    }

    static void hapusFolder(Path d) {
        if (!Files.exists(d)) return;
        try (var s = Files.walk(d)) {
            s.sorted(Comparator.reverseOrder()).forEach(p -> { try { Files.deleteIfExists(p); } catch (IOException ignored) { } });
        } catch (IOException ignored) {
        }
    }

    // ─── satu job ─────────────────────────────────────────────────────────────────
    static final class Batal extends RuntimeException {
        Batal() { super("dibatalkan server"); }
    }

    static void kerjakan(Map<String, Object> t) throws Exception {
        String job = teks(t, "job"), judul = Objects.requireNonNullElse(teks(t, "judul"), "");
        if (job == null || !job.matches("[0-9a-f]{20}")) throw new IOException("job tidak valid dari server");
        log("Render diterima: " + judul + " (" + job + ")");
        Path dir = RUMAH.resolve("kerja").resolve(job);
        AtomicBoolean batal = new AtomicBoolean(false);
        AtomicInteger persenKini = new AtomicInteger(0);
        AtomicLong spfMili = new AtomicLong(0);
        List<Process> proses = Collections.synchronizedList(new ArrayList<>());
        ScheduledExecutorService jadwal = Executors.newSingleThreadScheduledExecutor(r -> { Thread th = new Thread(r, "kabar"); th.setDaemon(true); return th; });
        Runnable kabar = () -> {
            try {
                Map<String, Object> isi = new LinkedHashMap<>();
                isi.put("job", job);
                isi.put("persen", persenKini.get());
                if (spfMili.get() > 0) isi.put("detik_per_frame", spfMili.get() / 1000.0);
                Jawab j = mintaJson("POST", "/api/am/perangkat/kabar", isi, Duration.ofSeconds(30));
                tulisStatus(job, judul, persenKini.get());
                if (Boolean.TRUE.equals(j.hasil().get("batal")) && batal.compareAndSet(false, true)) {
                    log("Server membatalkan render ini (sudah diambil perangkat lain / dipindah)");
                    synchronized (proses) { for (Process p : proses) p.destroyForcibly(); }
                }
            } catch (Dihapus e) {
                batal.set(true);
                synchronized (proses) { for (Process p : proses) p.destroyForcibly(); }
            } catch (Exception e) {
                log("Kabar gagal terkirim: " + e.getClass().getSimpleName());
            }
        };
        try {
            kabar.run();
            if (batal.get()) return;
            jadwal.scheduleAtFixedRate(kabar, KABAR_DETIK, KABAR_DETIK, TimeUnit.SECONDS);
            unduhKerja(job, dir, batal);
            Map<?, ?> info = (Map<?, ?>) Json.baca(Files.readString(dir.resolve("info.json")));
            Path video = render(dir, info, batal, persenKini, spfMili, proses);
            if (batal.get()) return;
            // kabar sekali lagi: render cepat (< KABAR_DETIK) tidak sempat melapor detik_per_frame,
            // dan server bisa membatalkan sebelum video diunggah
            kabar.run();
            if (batal.get()) return;
            unggah(job, video, batal);
            if (!batal.get()) log("Render selesai dan terkirim: " + judul);
        } catch (Batal e) {
            // kembali menunggu
        } catch (Dihapus e) {
            throw e;
        } catch (Exception e) {
            if (!batal.get()) {
                String pesan = e.getMessage() == null ? e.getClass().getSimpleName() : e.getMessage();
                log("Render gagal: " + pesan);
                try {
                    mintaJson("POST", "/api/am/perangkat/kabar", Map.of("job", job, "gagal", pesan.length() > 180 ? pesan.substring(0, 180) : pesan), Duration.ofSeconds(30));
                } catch (Dihapus d) {
                    throw d;
                } catch (Exception ignored) {
                }
            }
        } finally {
            jadwal.shutdownNow();
            synchronized (proses) { for (Process p : proses) p.destroyForcibly(); }
            for (Process p : new ArrayList<>(proses)) { try { p.waitFor(10, TimeUnit.SECONDS); } catch (InterruptedException ignored) { } }
            hapusFolder(dir);
            try { Files.deleteIfExists(RUMAH.resolve("kerja").resolve(job + ".zip")); } catch (IOException ignored) { }
            tulisStatus(null, null, 0);
            if (batal.get()) log("Render dihentikan: " + judul);
        }
    }

    static void unduhKerja(String job, Path dir, AtomicBoolean batal) throws Exception {
        Path zip = RUMAH.resolve("kerja").resolve(job + ".zip");
        Files.createDirectories(zip.getParent());
        for (int coba = 1; ; coba++) {
            if (batal.get()) throw new Batal();
            HttpRequest r = HttpRequest.newBuilder(URI.create(teks(konfig, "api") + "/api/am/perangkat/berkas?job=" + job))
                    .timeout(Duration.ofMinutes(30)).header("X-Perangkat", teks(konfig, "token")).header("User-Agent", "am-agen/" + VERSI).GET().build();
            HttpResponse<Path> res = HTTP.send(r, HttpResponse.BodyHandlers.ofFile(zip));
            if (res.statusCode() == 200) break;
            String isi = Files.exists(zip) ? Files.readString(zip) : "";
            if (res.statusCode() == 401) throw new Dihapus("Perangkat ini sudah tidak tersambung.");
            if (res.statusCode() == 409 && isi.contains("belum siap") && coba < 10) {
                Thread.sleep(5000);
                continue;
            }
            if (res.statusCode() == 409 || res.statusCode() == 410) {
                batal.set(true);
                throw new Batal();
            }
            throw new IOException("Berkas render tidak bisa diunduh (" + res.statusCode() + ")");
        }
        Files.createDirectories(dir);
        try (ZipInputStream z = new ZipInputStream(new BufferedInputStream(Files.newInputStream(zip)))) {
            ZipEntry e;
            while ((e = z.getNextEntry()) != null) {
                if (!namaAman(e.getName())) throw new IOException("Isi berkas render tidak aman: " + e.getName());
                Path p = dir.resolve(e.getName()).normalize();
                if (!p.startsWith(dir)) throw new IOException("Isi berkas render tidak aman: " + e.getName());
                if (e.isDirectory()) { Files.createDirectories(p); continue; }
                Files.createDirectories(p.getParent());
                Files.copy(z, p, StandardCopyOption.REPLACE_EXISTING);
            }
        }
        Files.deleteIfExists(zip);
    }

    static Path render(Path dir, Map<?, ?> info, AtomicBoolean batal, AtomicInteger persenKini, AtomicLong spfMili, List<Process> daftarProses) throws Exception {
        int w = (int) angka(info, "lebar"), h = (int) angka(info, "tinggi"), frame = (int) angka(info, "frame");
        double fpsD = ((Number) info.get("fps")).doubleValue();
        String fps = fpsD == Math.rint(fpsD) ? String.valueOf((long) fpsD) : String.valueOf(fpsD);
        if (w <= 0 || h <= 0 || frame <= 0) throw new IOException("info render tidak valid");
        Path app = folderApp();
        String jv = java(), ff = ffmpeg();
        String cp = AKAR.resolve("kelas") + File.pathSeparator + app + File.separator + "*";
        String env = System.getenv("AM_PROSES");
        int n = env != null && env.matches("\\d+") ? Math.max(1, Integer.parseInt(env)) : jumlahProses(Runtime.getRuntime().availableProcessors(), ramMB());
        List<int[]> bagian = potongan(frame, n);
        Path bag = Files.createDirectories(dir.resolve("bag"));
        log("Merender " + frame + " frame " + w + "x" + h + " dengan " + Math.min(n, bagian.size()) + " proses");
        ConcurrentLinkedQueue<Integer> sisa = new ConcurrentLinkedQueue<>();
        for (int i = 0; i < bagian.size(); i++) sisa.add(i);
        AtomicInteger selesai = new AtomicInteger(0);
        List<Throwable> galat = Collections.synchronizedList(new ArrayList<>());
        long t0 = System.nanoTime();
        List<Thread> benang = new ArrayList<>();
        for (int k = 0; k < Math.min(n, bagian.size()); k++) {
            Thread th = new Thread(() -> {
                Integer b;
                while (galat.isEmpty() && !batal.get() && (b = sisa.poll()) != null) {
                    int[] az = bagian.get(b);
                    try {
                        satuPotongan(dir, bag, b, az, jv, cp, app, ff, fps, w, h, batal, daftarProses);
                    } catch (Throwable e) {
                        galat.add(e);
                        return;
                    }
                    int s = selesai.addAndGet(az[1] - az[0]);
                    persenKini.set(persen(s, frame));
                    spfMili.set(Math.max(1, (System.nanoTime() - t0) / 1_000_000 / s));
                }
            }, "render-" + k);
            th.start();
            benang.add(th);
        }
        for (Thread th : benang) th.join();
        if (batal.get()) throw new Batal();
        if (!galat.isEmpty()) {
            Throwable e = galat.get(0);
            throw e instanceof Exception ex ? ex : new IOException(e.toString());
        }
        StringBuilder daftar = new StringBuilder();
        for (int i = 0; i < bagian.size(); i++) daftar.append("file '").append(i).append(".mp4'\n");
        Files.writeString(bag.resolve("daftar.txt"), daftar.toString());
        Path video = dir.resolve("video.mp4");
        Process p = new ProcessBuilder(ff, "-hide_banner", "-loglevel", "error", "-y", "-f", "concat", "-safe", "0", "-i", "daftar.txt",
                "-c", "copy", "-movflags", "+faststart", video.toString()).directory(bag.toFile())
                .redirectErrorStream(true).redirectOutput(bag.resolve("gabung.log").toFile()).start();
        if (p.waitFor() != 0) throw new IOException("Gabung video gagal: " + ekor(bag.resolve("gabung.log")));
        persenKini.set(90);
        return video;
    }

    static void satuPotongan(Path dir, Path bag, int b, int[] az, String jv, String cp, Path app, String ff, String fps, int w, int h,
                             AtomicBoolean batal, List<Process> daftarProses) throws Exception {
        List<String> perintahJava = new ArrayList<>(List.of(jv, "-Djava.awt.headless=true",
                "-Dcompose.application.resources.dir=" + app.resolve("resources"), "-Dskiko.library.path=" + app,
                "-XX:+UseSerialGC", "-Xmx768m", "-XX:TieredStopAtLevel=1", "--enable-native-access=ALL-UNNAMED",
                "-cp", cp, "AmRender", "adegan.xml", fps, String.valueOf(w), String.valueOf(h), String.valueOf(az[0]), String.valueOf(az[1])));
        ProcessBuilder pj = new ProcessBuilder(perintahJava).directory(dir.toFile()).redirectError(bag.resolve(b + ".log").toFile());
        ProcessBuilder pf = new ProcessBuilder(ff, "-hide_banner", "-loglevel", "error", "-y", "-f", "rawvideo", "-pix_fmt", "bgra",
                "-s", w + "x" + h, "-r", fps, "-i", "-", "-c:v", "libx264", "-preset", "veryfast", "-crf", "20", "-pix_fmt", "yuv420p",
                "-threads", "1", bag.resolve(b + ".mp4").toString())
                .directory(dir.toFile()).redirectError(bag.resolve(b + "-ffmpeg.log").toFile()).redirectOutput(ProcessBuilder.Redirect.DISCARD);
        List<Process> ps;
        synchronized (daftarProses) {
            if (batal.get()) throw new Batal();
            ps = ProcessBuilder.startPipeline(List.of(pj, pf));
            daftarProses.addAll(ps);
        }
        try {
            for (Process p : ps) {
                while (!p.waitFor(1, TimeUnit.SECONDS)) if (batal.get()) { for (Process q : ps) q.destroyForcibly(); throw new Batal(); }
            }
            if (batal.get()) throw new Batal();
            int kj = ps.get(0).exitValue(), kf = ps.get(1).exitValue();
            if (kj != 0 || kf != 0)
                throw new IOException("potongan " + b + " gagal (mesin " + kj + ", ffmpeg " + kf + ") " + ekor(bag.resolve(b + ".log")) + " " + ekor(bag.resolve(b + "-ffmpeg.log")));
        } finally {
            daftarProses.removeAll(ps);
        }
    }

    static String ekor(Path f) {
        try {
            String s = Files.readString(f, StandardCharsets.UTF_8).trim();
            return s.length() > 160 ? s.substring(s.length() - 160) : s;
        } catch (IOException e) {
            return "";
        }
    }

    static void unggah(String job, Path video, AtomicBoolean batal) throws Exception {
        long ukuran = Files.size(video);
        int dari = (int) Math.max(1, (ukuran + BAGIAN - 1) / BAGIAN);
        log("Mengirim video (" + (ukuran >> 10) + " KB, " + dari + " bagian)");
        try (RandomAccessFile f = new RandomAccessFile(video.toFile(), "r")) {
            for (int ke = 0; ke < dari; ke++) {
                byte[] isi = new byte[(int) Math.min(BAGIAN, ukuran - (long) ke * BAGIAN)];
                f.seek((long) ke * BAGIAN);
                f.readFully(isi);
                for (int coba = 1; ; coba++) {
                    if (batal.get()) throw new Batal();
                    Jawab j;
                    try {
                        j = minta("POST", "/api/am/perangkat/video?job=" + job + "&ke=" + ke + "&dari=" + dari,
                                HttpRequest.BodyPublishers.ofByteArray(isi), "application/octet-stream", Duration.ofMinutes(10));
                    } catch (IOException e) {
                        if (coba >= 5) throw e;
                        Thread.sleep(5000L * coba);
                        continue;
                    }
                    if (j.status == 200) break;
                    if (j.status == 409 && j.pesan().contains("bukan milik")) { batal.set(true); throw new Batal(); }
                    if (j.status == 409 && j.pesan().contains("bagian 0")) { ke = -1; break; } // server kehilangan unggahan: ulang dari awal
                    if (j.status >= 500 && coba < 5) { Thread.sleep(5000L * coba); continue; }
                    throw new IOException(j.pesan());
                }
            }
        }
    }

    static String enc(String s) { return URLEncoder.encode(s, StandardCharsets.UTF_8); }
}
