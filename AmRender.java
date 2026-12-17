import app.absentmotion.model.Scene;
import app.absentmotion.pc.engine.DesktopEngine;
import app.absentmotion.pc.platform.DesktopPlatform;

import java.awt.image.BufferedImage;
import java.io.BufferedOutputStream;
import java.io.File;
import java.io.OutputStream;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.file.Files;

/**
 * Render adegan (XML Alight Motion / AbsentMotion) frame demi frame ke stdout sebagai rawvideo BGRA,
 * untuk diteruskan ke ffmpeg. Mesin dimuat sekali.
 *
 * Pakai: AmRender <adegan.xml> <fps> <lebar> <tinggi> [frameAwal] [frameAkhir]
 * Info (stderr): "INFO lebar tinggi fps totalMs", lalu "KEMAJUAN n/total" berkala.
 */
public class AmRender {
    public static void main(String[] a) throws Exception {
        File sumber = new File(a[0]);
        String xml = Files.readString(sumber.toPath());
        // Scene adalah value class Kotlin: di JVM berupa XmlNode dan nama metodenya diacak, jadi dipanggil lewat reflection.
        Object scene = Scene.Companion.getClass().getMethod("parse-1xppV5o", String.class).invoke(Scene.Companion, xml);
        if (!"0".equals(System.getenv("AM_MIGRASI"))) scene = migrasi(scene, sumber.getAbsoluteFile().getParentFile());
        double fps = Double.parseDouble(a[1]);
        int w = Integer.parseInt(a[2]), h = Integer.parseInt(a[3]);
        int total = Integer.parseInt(atribut(xml, "totalTime", "10000"));
        int semua = (int) Math.floor(total * fps / 1000.0);
        // rentang FRAME [awal, akhir) supaya beberapa proses bisa membagi satu video tanpa celah/tumpang tindih
        int awal = a.length > 4 ? Math.max(0, Integer.parseInt(a[4])) : 0;
        int akhirF = a.length > 5 ? Math.min(semua, Integer.parseInt(a[5])) : semua;
        int jumlah = Math.max(0, akhirF - awal);
        System.err.println("INFO " + w + " " + h + " " + fps + " " + total + " frame=" + jumlah);
        try (DesktopEngine engine = new DesktopEngine(DesktopPlatform.INSTANCE.assets(), null, true)) {
            System.err.println("INFO efek=" + (engine.getDefinitions().size() - engine.getLoadErrors().size()) + " gagal=" + engine.getLoadErrors());
            DesktopEngine.class.getMethod("setScene-0xCmewY", app.absentmotion.model.XmlNode.class, File.class)
                .invoke(engine, scene, sumber.getAbsoluteFile().getParentFile());
            OutputStream out = new BufferedOutputStream(System.out, 1 << 22);
            int[] px = new int[w * h];
            ByteBuffer buf = ByteBuffer.allocate(w * h * 4).order(ByteOrder.LITTLE_ENDIAN);
            long t0 = System.nanoTime();
            for (int i = 0; i < jumlah; i++) {
                int t = (int) Math.round((awal + i) * 1000.0 / fps);
                BufferedImage img = engine.render(t, w, h);
                img.getRGB(0, 0, w, h, px, 0, w);
                buf.clear();
                buf.asIntBuffer().put(px);
                out.write(buf.array(), 0, w * h * 4);
                if (i % 60 == 0) System.err.printf("KEMAJUAN %d/%d %.1f fps%n", i, jumlah, i / Math.max(1e-9, (System.nanoTime() - t0) / 1e9));
            }
            out.flush();
            System.err.printf("SELESAI %d frame %.1f detik%n", jumlah, (System.nanoTime() - t0) / 1e9);
        }
    }

    /** Jalur impor AbsentMotion untuk proyek Alight Motion: terjemahkan efek AM (foreign.json) ke efek mesin. */
    static Object migrasi(Object scene, File dasar) throws Exception {
        File efek = new File(DesktopPlatform.INSTANCE.assets(), "effects");
        kotlin.jvm.functions.Function1<String, java.io.InputStream> buka = nama -> {
            try { return new java.io.FileInputStream(new File(efek, nama)); } catch (Exception e) { throw new RuntimeException(e); }
        };
        Object katalog = app.absentmotion.effects.EffectCatalog.Companion.getClass()
            .getMethod("parse$default", app.absentmotion.effects.EffectCatalog.Companion.getClass(), String.class, kotlin.jvm.functions.Function1.class, int.class, Object.class)
            .invoke(null, app.absentmotion.effects.EffectCatalog.Companion, null, buka, 1, null);
        kotlin.jvm.functions.Function1<String, kotlin.Pair<Integer, Integer>> ukuran = uri -> {
            try {
                File f = new File(dasar, uri);
                java.awt.image.BufferedImage g = javax.imageio.ImageIO.read(f);
                return g == null ? null : new kotlin.Pair<>(g.getWidth(), g.getHeight());
            } catch (Exception e) { return null; }
        };
        String aturan = Files.readString(new File(efek, "foreign.json").toPath());
        Object migrasi = app.absentmotion.compat.EffectMigration.Companion
            .parse(aturan, (app.absentmotion.effects.EffectCatalog) katalog, ukuran);
        Object hasil = migrasi.getClass().getMethod("migrate-p4p_s_Y", app.absentmotion.model.XmlNode.class).invoke(migrasi, scene);
        Object baru = hasil.getClass().getMethod("getScene-7ILiDAA").invoke(hasil);
        System.err.println("MIGRASI diubah=" + hasil.getClass().getMethod("getConverted").invoke(hasil)
            + " dibuang=" + hasil.getClass().getMethod("getDropped").invoke(hasil));
        return baru;
    }

    static String atribut(String xml, String nama, String bawaan) {
        java.util.regex.Matcher m = java.util.regex.Pattern.compile("<scene\\b[^>]*\\b" + nama + "=\"([^\"]*)\"").matcher(xml);
        return m.find() ? m.group(1) : bawaan;
    }
}
