package com.taxoffix.mileage;

import android.Manifest;
import android.content.ContentResolver;
import android.content.ContentValues;
import android.media.MediaScannerConnection;
import android.net.Uri;
import android.os.Build;
import android.os.Environment;
import android.provider.MediaStore;
import android.webkit.MimeTypeMap;
import com.getcapacitor.PermissionState;
import com.getcapacitor.Plugin;
import com.getcapacitor.PluginCall;
import com.getcapacitor.PluginMethod;
import com.getcapacitor.annotation.CapacitorPlugin;
import com.getcapacitor.annotation.Permission;
import com.getcapacitor.annotation.PermissionCallback;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.util.Locale;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/** Guarda un archivo en Descargas/TaxOffix sin abrir el navegador. Va directo al disco: sirve para grabaciones largas. */
@CapacitorPlugin(
    name = "Descargas",
    permissions = @Permission(alias = DescargasPlugin.ALMACEN, strings = { Manifest.permission.WRITE_EXTERNAL_STORAGE })
)
public class DescargasPlugin extends Plugin {

    static final String ALMACEN = "almacen";
    private static final String CARPETA = "TaxOffix";
    private static final int LARGO_NOMBRE = 120;

    private final ExecutorService trabajo = Executors.newFixedThreadPool(2);

    @PluginMethod
    public void guardar(PluginCall call) {
        // Desde Android 10 guardar en Descargas no necesita permiso
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q && getPermissionState(ALMACEN) != PermissionState.GRANTED) {
            requestPermissionForAlias(ALMACEN, call, "conPermiso");
            return;
        }
        trabajo.execute(() -> descargar(call));
    }

    @PermissionCallback
    private void conPermiso(PluginCall call) {
        if (getPermissionState(ALMACEN) == PermissionState.GRANTED) trabajo.execute(() -> descargar(call));
        else call.reject("Sin permiso para guardar archivos");
    }

    private void descargar(PluginCall call) {
        HttpURLConnection conexion = null;
        try {
            URL url = new URL(call.getString("url", ""));
            if (!url.getProtocol().matches("https?")) throw new IOException("Enlace no válido");
            conexion = (HttpURLConnection) url.openConnection();
            conexion.setConnectTimeout(20_000);
            conexion.setReadTimeout(60_000);
            // Sin compresión, para poder comparar el tamaño
            conexion.setRequestProperty("Accept-Encoding", "identity");
            if (conexion.getResponseCode() != HttpURLConnection.HTTP_OK) throw new IOException("HTTP " + conexion.getResponseCode());
            long esperado = conexion.getContentLengthLong();
            String nombre = limpio(call.getString("nombre", ""));
            String tipo = tipo(nombre, call.getString("tipo"));
            try (InputStream entrada = conexion.getInputStream()) {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) guardarEnDescargas(entrada, nombre, tipo, esperado);
                else guardarEnCarpeta(entrada, nombre, tipo, esperado);
            }
            call.resolve();
        } catch (IOException | RuntimeException e) {
            // Sin el detalle: puede llevar el enlace del archivo
            call.reject("No se pudo descargar el archivo");
        } finally {
            if (conexion != null) conexion.disconnect();
        }
    }

    @androidx.annotation.RequiresApi(Build.VERSION_CODES.Q)
    private void guardarEnDescargas(InputStream entrada, String nombre, String tipo, long esperado) throws IOException {
        ContentResolver archivos = getContext().getContentResolver();
        ContentValues datos = new ContentValues();
        datos.put(MediaStore.MediaColumns.DISPLAY_NAME, nombre);
        datos.put(MediaStore.MediaColumns.MIME_TYPE, tipo);
        datos.put(MediaStore.MediaColumns.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS + "/" + CARPETA);
        datos.put(MediaStore.MediaColumns.IS_PENDING, 1);
        Uri destino = archivos.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, datos);
        if (destino == null) throw new IOException("Sin destino");
        try {
            try (OutputStream salida = archivos.openOutputStream(destino)) {
                copiar(entrada, salida, esperado);
            }
            datos.clear();
            datos.put(MediaStore.MediaColumns.IS_PENDING, 0);
            archivos.update(destino, datos, null, null);
        } catch (IOException | RuntimeException e) {
            archivos.delete(destino, null, null);
            throw e;
        }
    }

    private void guardarEnCarpeta(InputStream entrada, String nombre, String tipo, long esperado) throws IOException {
        File carpeta = new File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS), CARPETA);
        if (!carpeta.isDirectory() && !carpeta.mkdirs()) throw new IOException("Sin carpeta");
        int punto = nombre.lastIndexOf('.');
        String base = punto > 0 ? nombre.substring(0, punto) : nombre;
        String extension = punto > 0 ? nombre.substring(punto) : "";
        File destino = new File(carpeta, nombre);
        for (int copia = 1; !destino.createNewFile(); copia++) destino = new File(carpeta, base + " (" + copia + ")" + extension);
        try (OutputStream salida = new FileOutputStream(destino)) {
            copiar(entrada, salida, esperado);
        } catch (IOException e) {
            destino.delete();
            throw e;
        }
        MediaScannerConnection.scanFile(getContext(), new String[] { destino.getPath() }, new String[] { tipo }, null);
    }

    private static void copiar(InputStream entrada, OutputStream salida, long esperado) throws IOException {
        if (salida == null) throw new IOException("Sin destino");
        byte[] trozo = new byte[64 * 1024];
        long total = 0;
        for (int leido; (leido = entrada.read(trozo)) != -1; total += leido) salida.write(trozo, 0, leido);
        if (esperado >= 0 && total != esperado) throw new IOException("Archivo incompleto");
    }

    /** Sin rutas ni caracteres que el teléfono no admite; un nombre largo conserva su extensión. */
    static String limpio(String nombre) {
        String limpio = nombre.replaceAll("[\\\\/:*?\"<>|\\p{Cntrl}]", "_").replaceAll("^[.\\s]+", "").trim();
        if (limpio.isEmpty()) return "Documento";
        if (limpio.length() <= LARGO_NOMBRE) return limpio;
        int punto = limpio.lastIndexOf('.');
        String extension = punto > 0 && limpio.length() - punto <= 10 ? limpio.substring(punto) : "";
        return limpio.substring(0, LARGO_NOMBRE - extension.length()) + extension;
    }

    /** Manda la extensión: con otro tipo, Android le añadiría una segunda. */
    private static String tipo(String nombre, String dado) {
        int punto = nombre.lastIndexOf('.');
        String porNombre = punto < 0
            ? null
            : MimeTypeMap.getSingleton().getMimeTypeFromExtension(nombre.substring(punto + 1).toLowerCase(Locale.ROOT));
        if (porNombre != null) return porNombre;
        return punto < 0 && dado != null && !dado.isEmpty() ? dado.split(";")[0].trim() : "application/octet-stream";
    }

    @Override
    protected void handleOnDestroy() {
        trabajo.shutdown();
    }
}
