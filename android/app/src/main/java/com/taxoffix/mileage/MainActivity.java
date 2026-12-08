package com.taxoffix.mileage;

import android.os.Bundle;
import com.getcapacitor.BridgeActivity;

public class MainActivity extends BridgeActivity {

    @Override
    public void onCreate(Bundle savedInstanceState) {
        registerPlugin(LlamadaEnCursoPlugin.class);
        registerPlugin(RecorridoEnCursoPlugin.class);
        registerPlugin(TimbreLlamadaPlugin.class);
        super.onCreate(savedInstanceState);
    }
}
