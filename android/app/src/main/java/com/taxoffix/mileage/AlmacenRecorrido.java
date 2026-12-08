package com.taxoffix.mileage;

import android.content.ContentValues;
import android.content.Context;
import android.content.SharedPreferences;
import android.database.Cursor;
import android.database.sqlite.SQLiteDatabase;
import android.database.sqlite.SQLiteOpenHelper;
import android.location.Location;
import com.getcapacitor.JSArray;
import com.getcapacitor.JSObject;
import java.io.File;

/**
 * Lo que graba {@link ServicioRecorrido}: cada posición y el estado del viaje. Sobrevive a que Android cierre
 * la app. Vive en la carpeta sin copia de seguridad: las rutas no salen del teléfono por esa vía.
 */
final class AlmacenRecorrido extends SQLiteOpenHelper {

    private static final int VERSION = 1;
    private static AlmacenRecorrido instancia;
    private final SharedPreferences estado;

    static synchronized AlmacenRecorrido de(Context contexto) {
        if (instancia == null) instancia = new AlmacenRecorrido(contexto.getApplicationContext());
        return instancia;
    }

    private AlmacenRecorrido(Context contexto) {
        super(contexto, new File(contexto.getNoBackupFilesDir(), "recorrido.db").getPath(), null, VERSION);
        estado = contexto.getSharedPreferences("recorrido_en_curso", Context.MODE_PRIVATE);
    }

    @Override
    public void onCreate(SQLiteDatabase db) {
        db.execSQL(
            "CREATE TABLE puntos (id INTEGER PRIMARY KEY AUTOINCREMENT, viaje TEXT NOT NULL, hora INTEGER NOT NULL, " +
            "latitud REAL NOT NULL, longitud REAL NOT NULL, precision REAL NOT NULL, velocidad REAL, altitud REAL, rumbo REAL)"
        );
        db.execSQL("CREATE INDEX puntos_viaje ON puntos (viaje, id)");
    }

    @Override
    public void onUpgrade(SQLiteDatabase db, int anterior, int nueva) {}

    void agregar(String viaje, Location posicion) {
        ContentValues fila = new ContentValues();
        fila.put("viaje", viaje);
        fila.put("hora", posicion.getTime());
        fila.put("latitud", posicion.getLatitude());
        fila.put("longitud", posicion.getLongitude());
        fila.put("precision", posicion.getAccuracy());
        if (posicion.hasSpeed()) fila.put("velocidad", posicion.getSpeed());
        if (posicion.hasAltitude()) fila.put("altitud", posicion.getAltitude());
        if (posicion.hasBearing()) fila.put("rumbo", posicion.getBearing());
        getWritableDatabase().insertOrThrow("puntos", null, fila);
    }

    /** Puntos posteriores a `desde`, en el orden en que se grabaron. */
    JSArray puntos(String viaje, long desde, int limite) {
        JSArray puntos = new JSArray();
        String[] filtro = { viaje, String.valueOf(desde) };
        try (
            Cursor c = getReadableDatabase()
                .query(
                    "puntos",
                    new String[] { "id", "hora", "latitud", "longitud", "precision", "velocidad", "altitud", "rumbo" },
                    "viaje = ? AND id > ? AND id <= " + estado.getLong("corte", Long.MAX_VALUE),
                    filtro,
                    null,
                    null,
                    "id",
                    String.valueOf(limite)
                )
        ) {
            while (c.moveToNext()) {
                JSObject punto = new JSObject();
                punto.put("id", c.getLong(0));
                punto.put("timestamp", c.getLong(1));
                punto.put("latitude", c.getDouble(2));
                punto.put("longitude", c.getDouble(3));
                punto.put("accuracy", c.getDouble(4));
                if (!c.isNull(5)) punto.put("speed", c.getDouble(5));
                if (!c.isNull(6)) punto.put("altitude", c.getDouble(6));
                if (!c.isNull(7)) punto.put("heading", c.getDouble(7));
                puntos.put(punto);
            }
        }
        return puntos;
    }

    void empezar(String viaje, int minutosParada) {
        // Pausado mientras esperaba: lo retenido fue después de llegar
        long corte = estado.getLong("corte", Long.MAX_VALUE);
        if (corte < Long.MAX_VALUE) getWritableDatabase().delete("puntos", "id > " + corte, null);
        estado.edit().putString("viaje", viaje).putInt("minutosParada", minutosParada).putLong("termino", 0).remove("corte").commit();
    }

    /** Vehículo detenido: lo que se grabe desde aquí espera a saber si el viaje sigue. */
    void retener() {
        long ultimo;
        try (Cursor c = getReadableDatabase().rawQuery("SELECT COALESCE(MAX(id), 0) FROM puntos", null)) {
            ultimo = c.moveToFirst() ? c.getLong(0) : 0;
        }
        estado.edit().putLong("corte", ultimo).commit();
    }

    /** Volvió a arrancar: lo retenido es parte del viaje. */
    void continuar() {
        estado.edit().remove("corte").commit();
    }

    String viaje() {
        return estado.getString("viaje", null);
    }

    int minutosParada() {
        return estado.getInt("minutosParada", 0);
    }

    /** Hora en que el viaje terminó solo; 0 si no ha terminado. */
    long termino() {
        return estado.getLong("termino", 0);
    }

    void terminar(long hora) {
        estado.edit().putLong("termino", hora).commit();
    }

    /** La app ya guardó el viaje en su propia cola. */
    void borrar(String viaje) {
        getWritableDatabase().delete("puntos", "viaje = ?", new String[] { viaje });
        if (viaje.equals(viaje())) estado.edit().clear().commit();
    }
}
