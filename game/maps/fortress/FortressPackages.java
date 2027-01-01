import acmi.l2.clientmod.io.UnrealPackage;
import java.io.ByteArrayOutputStream;
import java.io.DataOutputStream;
import java.io.File;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.util.StringJoiner;

// Source-file launcher entry point. Use the local L2PE package API in read-only
// mode. Only the fortress records needed by Godot travel over the process pipe.
class FortressPackages {
    private static boolean wanted(String type, String name, boolean render) {
        return switch (type) {
            case "Engine.Model" -> name.equals("20_20.Model798");
            case "Engine.StaticMeshActor" -> true;
            case "Engine.Light" -> render;
            case "Engine.StaticMesh" -> name.startsWith("Oren_HED_S.") || render && (
                name.startsWith("Dungeon_deco_S.") || name.startsWith("field_deco_S.corpse.")
                || name.equals("interior_B_elf_s.interior_B_elf_s09")
                || name.equals("FX_E_S.Flameset.Default_Flame01"));
            case "Engine.Texture", "Engine.Shader" -> render && (
                name.startsWith("Oren_HED_T2.") || name.startsWith("Dungeon_Deco_T.")
                || name.startsWith("interior_B_elf_t.") || name.startsWith("field_deco_T.corpse.")
                || name.startsWith("FX_E_T.Flameset.de_fire_00")
                || name.startsWith("FX_E_T.WaterSurfaceSet.ocean")
                || name.equals("FX_E_T.Flameset.de_fire_glow"));
            default -> false;
        };
    }

    private static void writeBlock(DataOutputStream out, byte[] data) throws IOException {
        out.writeInt(Integer.reverseBytes(data.length));
        out.write(data);
    }

    private static void readPackage(File file, boolean render, DataOutputStream out) throws IOException {
        try (var pkg = new UnrealPackage(file, true)) {
            var names = new StringJoiner("\n");
            for (int i = 0; i < pkg.getNameTable().size(); i++) {
                names.add(pkg.nameReference(i));
            }
            // Unreal object references are one-based exports or negative imports.
            var objects = new StringJoiner("\n");
            objects.add("");
            for (var entry : pkg.getExportTable()) {
                objects.add(entry.getObjectFullName());
            }
            for (int i = pkg.getImportTable().size() - 1; i >= 0; i--) {
                objects.add(pkg.getImportTable().get(i).getObjectFullName());
            }
            var buffer = new ByteArrayOutputStream();
            var records = new DataOutputStream(buffer);
            writeBlock(records, names.toString().getBytes(StandardCharsets.UTF_8));
            writeBlock(records, objects.toString().getBytes(StandardCharsets.UTF_8));
            for (var entry : pkg.getExportTable()) {
                String type = entry.getFullClassName();
                if (wanted(type, entry.getObjectFullName(), render)) {
                    records.writeInt(Integer.reverseBytes(entry.getObjectReference()));
                    writeBlock(records, type.getBytes(StandardCharsets.UTF_8));
                    writeBlock(records, entry.getObjectRawData());
                }
            }
            writeBlock(out, buffer.toByteArray());
        }
    }

    public static void main(String[] args) throws IOException {
        var out = new DataOutputStream(System.out);
        for (int i = 2; i < args.length; i++) {
            readPackage(new File(args[0], args[i]), args[1].equals("render"), out);
        }
        out.flush();
    }
}
