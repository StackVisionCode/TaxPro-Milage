package com.taxoffix.mileage;

import android.content.Context;
import android.content.SharedPreferences;
import android.security.keystore.KeyGenParameterSpec;
import android.security.keystore.KeyProperties;
import android.util.Base64;
import com.getcapacitor.JSObject;
import com.getcapacitor.Plugin;
import com.getcapacitor.PluginCall;
import com.getcapacitor.PluginMethod;
import com.getcapacitor.annotation.CapacitorPlugin;
import java.nio.charset.StandardCharsets;
import java.security.GeneralSecurityException;
import java.security.KeyStore;
import javax.crypto.Cipher;
import javax.crypto.KeyGenerator;
import javax.crypto.SecretKey;
import javax.crypto.spec.GCMParameterSpec;

/**
 * Sesión cifrada con una clave del Keystore que no sale del teléfono. A diferencia del plugin de la huella, se puede
 * leer con el teléfono bloqueado: hace falta para contestar una llamada sin desbloquear.
 */
@CapacitorPlugin(name = "SesionSegura")
public class SesionSeguraPlugin extends Plugin {

    private static final String ALMACEN = "AndroidKeyStore";
    private static final String CLAVE = "taxoffix.sesion";
    private static final String PREFERENCIAS = "sesion_segura";
    private static final String DATO = "sesion";
    private static final int LARGO_IV = 12;

    static boolean hay(Context context) {
        return preferencias(context).contains(DATO);
    }

    @PluginMethod
    public void leer(PluginCall call) {
        String guardado = preferencias(getContext()).getString(DATO, null);
        JSObject respuesta = new JSObject();
        if (guardado != null) {
            try {
                respuesta.put("valor", descifrar(guardado));
            } catch (Exception e) {
                call.reject("No se pudo leer la sesión", e);
                return;
            }
        }
        call.resolve(respuesta);
    }

    @PluginMethod
    public void guardar(PluginCall call) {
        String valor = call.getString("valor");
        if (valor == null) {
            call.reject("Falta la sesión");
            return;
        }
        try {
            if (preferencias(getContext()).edit().putString(DATO, cifrar(valor)).commit()) call.resolve();
            else call.reject("No se pudo guardar la sesión");
        } catch (Exception e) {
            call.reject("No se pudo guardar la sesión", e);
        }
    }

    @PluginMethod
    public void borrar(PluginCall call) {
        if (preferencias(getContext()).edit().remove(DATO).commit()) call.resolve();
        else call.reject("No se pudo borrar la sesión");
    }

    private static SharedPreferences preferencias(Context context) {
        return context.getSharedPreferences(PREFERENCIAS, Context.MODE_PRIVATE);
    }

    private static String cifrar(String valor) throws Exception {
        Cipher cifrador = Cipher.getInstance("AES/GCM/NoPadding");
        cifrador.init(Cipher.ENCRYPT_MODE, clave());
        byte[] iv = cifrador.getIV();
        byte[] cifrado = cifrador.doFinal(valor.getBytes(StandardCharsets.UTF_8));
        byte[] todo = new byte[iv.length + cifrado.length];
        System.arraycopy(iv, 0, todo, 0, iv.length);
        System.arraycopy(cifrado, 0, todo, iv.length, cifrado.length);
        return Base64.encodeToString(todo, Base64.NO_WRAP);
    }

    private static String descifrar(String guardado) throws Exception {
        byte[] todo = Base64.decode(guardado, Base64.NO_WRAP);
        if (todo.length <= LARGO_IV) throw new GeneralSecurityException("Sesión incompleta");
        Cipher cifrador = Cipher.getInstance("AES/GCM/NoPadding");
        cifrador.init(Cipher.DECRYPT_MODE, clave(), new GCMParameterSpec(128, todo, 0, LARGO_IV));
        return new String(cifrador.doFinal(todo, LARGO_IV, todo.length - LARGO_IV), StandardCharsets.UTF_8);
    }

    private static synchronized SecretKey clave() throws Exception {
        KeyStore almacen = KeyStore.getInstance(ALMACEN);
        almacen.load(null);
        SecretKey clave = (SecretKey) almacen.getKey(CLAVE, null);
        if (clave != null) return clave;
        KeyGenerator generador = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, ALMACEN);
        generador.init(
            new KeyGenParameterSpec.Builder(CLAVE, KeyProperties.PURPOSE_ENCRYPT | KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .build()
        );
        return generador.generateKey();
    }
}
