package com.taxoffix.mileage;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

public class DescargasPluginTest {

    @Test
    public void elNombreNoPuedeSalirDeLaCarpeta() {
        assertEquals("_.._W-2_2025.pdf", DescargasPlugin.limpio("../../W-2/2025.pdf"));
        assertEquals("Documento", DescargasPlugin.limpio(" .. "));
    }

    @Test
    public void unNombreLargoConservaSuExtension() {
        String nombre = DescargasPlugin.limpio("a".repeat(300) + ".pdf");
        assertEquals(120, nombre.length());
        assertTrue(nombre.endsWith(".pdf"));
    }
}
