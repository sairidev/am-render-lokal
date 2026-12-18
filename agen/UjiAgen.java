import java.util.List;
import java.util.Map;

/** Tes unit agen (tanpa dependensi): java -cp k UjiAgen -> "SEMUA LULUS". */
public class UjiAgen {
    static int gagal = 0;

    static void cek(boolean benar, String nama) {
        System.out.println((benar ? "ok   " : "GAGAL ") + nama);
        if (!benar) gagal++;
    }

    public static void main(String[] a) throws Exception {
        List<int[]> p = AmAgen.potongan(30, 4);
        cek(p.size() == 5 && p.get(0)[0] == 0 && p.get(0)[1] == 6 && p.get(4)[0] == 24 && p.get(4)[1] == 30, "potongan(30, 4) = 5 x 6 frame");
        List<int[]> q = AmAgen.potongan(1000, 4);
        cek(q.get(0)[1] - q.get(0)[0] == 24 && q.get(q.size() - 1)[1] == 1000, "potongan(1000, 4) ukuran 24, berakhir di 1000");
        cek(AmAgen.potongan(1, 4).size() == 1 && AmAgen.potongan(1, 4).get(0)[1] == 1, "potongan(1, 4) satu potongan");
        cek(AmAgen.jumlahProses(8, 3000) == 3, "jumlahProses(8, 3000) == 3");
        cek(AmAgen.jumlahProses(8, 1000) == 1, "jumlahProses(8, 1000) == 1");
        cek(AmAgen.jumlahProses(2, 16000) == 2, "jumlahProses(2, 16000) == 2");
        cek(AmAgen.persen(15, 30) == 45, "persen(15, 30) == 45");
        cek(AmAgen.persen(0, 0) == 0, "persen(0, 0) == 0");

        @SuppressWarnings("unchecked")
        Map<String, Object> j = (Map<String, Object>) AmAgen.Json.baca("{\"a\":[1,2.5,\"x\\\"y\\u0041\"],\"b\":true,\"c\":null,\"d\":{\"e\":-3}}");
        List<?> arr = (List<?>) j.get("a");
        cek(((Number) arr.get(0)).intValue() == 1 && ((Number) arr.get(1)).doubleValue() == 2.5 && "x\"yA".equals(arr.get(2)), "Json.baca larik + string escape");
        cek(Boolean.TRUE.equals(j.get("b")) && j.containsKey("c") && j.get("c") == null, "Json.baca bool + null");
        cek(((Number) ((Map<?, ?>) j.get("d")).get("e")).intValue() == -3, "Json.baca objek bersarang");
        String t = AmAgen.Json.tulis(Map.of("k", "a\"b\n"));
        cek("{\"k\":\"a\\\"b\\n\"}".equals(t), "Json.tulis escape");

        cek(!AmAgen.namaAman("../x"), "namaAman tolak ..");
        cek(!AmAgen.namaAman("/etc/passwd"), "namaAman tolak jalur mutlak");
        cek(!AmAgen.namaAman("m\\..\\x"), "namaAman tolak .. dengan backslash");
        cek(!AmAgen.namaAman("C:/x"), "namaAman tolak huruf drive");
        cek(AmAgen.namaAman("m/kotak.png") && AmAgen.namaAman("adegan.xml"), "namaAman terima nama biasa");

        // folder data bawaan
        cek(AmAgen.rumahBawaan("/x/r", "C:\\L", "/h", true).toString().equals(java.nio.file.Paths.get("/x/r").toString()), "rumahBawaan: AM_RUMAH menang");
        cek(AmAgen.rumahBawaan(null, "C:\\L", "/h", true).equals(java.nio.file.Paths.get("C:\\L", "am-render")), "rumahBawaan: Windows -> %LOCALAPPDATA%\\am-render");
        cek(AmAgen.rumahBawaan("", null, "/h", false).equals(java.nio.file.Paths.get("/h", ".am-render")), "rumahBawaan: lainnya -> ~/.am-render");

        // java untuk render: jre/ dulu, lalu runtime bundel, lalu jre-agen/ (bundel x64 resmi tidak punya bin/java)
        java.nio.file.Path akar = java.nio.file.Files.createTempDirectory("uji-akar");
        AmAgen.AKAR = akar;
        String exe = System.getProperty("os.name").toLowerCase().contains("win") ? "java.exe" : "java";
        java.nio.file.Path agenJava = akar.resolve("jre-agen/bin/" + exe);
        java.nio.file.Files.createDirectories(agenJava.getParent());
        java.nio.file.Files.writeString(agenJava, "");
        agenJava.toFile().setExecutable(true);
        java.nio.file.Files.createDirectories(akar.resolve("AbsentMotion/lib/runtime"));
        cek(AmAgen.java().equals(agenJava.toString()), "java() pakai jre-agen kalau runtime bundel tanpa bin/java");
        java.nio.file.Path jre = akar.resolve("jre/bin/" + exe);
        java.nio.file.Files.createDirectories(jre.getParent());
        java.nio.file.Files.writeString(jre, "");
        jre.toFile().setExecutable(true);
        cek(AmAgen.java().equals(jre.toString()), "java() utamakan jre/");

        System.out.println(gagal == 0 ? "SEMUA LULUS" : gagal + " GAGAL");
        System.exit(gagal == 0 ? 0 : 1);
    }
}
