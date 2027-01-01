package com.joypawbs.metrosd

import org.junit.Assert.*
import org.junit.Test

class ModelTest {
    @Test fun amountsUseCentsAndBothDecimalSeparators() {
        assertEquals(3550L, parseAmount("35,50"))
        assertEquals(3550L, parseAmount("35.5"))
        assertEquals(0L, parseAmount("0"))
        assertEquals("RD$35.5", money(3550))
    }

    @Test fun rejectInvalidAmounts() {
        listOf("", "1.234", "-20", "NaN", "1e10", "1000000", "1,1.1").forEach {
            assertNull(parseAmount(it))
        }
    }

    @Test fun stationNamesAreNormalized() {
        assertEquals("mama tingo", "  MAMÁ   Tingó  ".key())
        assertEquals("o27", "O27".key())
    }
}
