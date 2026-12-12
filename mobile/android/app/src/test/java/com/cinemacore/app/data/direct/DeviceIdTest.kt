package com.cinemacore.app.data.direct

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class DeviceIdTest {
    @Test
    fun `generated ids are 32 lowercase hex`() {
        repeat(20) {
            assertTrue(DeviceId.isValid(DeviceId.generate()))
        }
    }

    @Test
    fun `ids of the wrong shape are rejected`() {
        assertFalse(DeviceId.isValid(""))
        assertFalse(DeviceId.isValid("aabbccddeeff0011223344556677889"))
        assertFalse(DeviceId.isValid("AABBCCDDEEFF00112233445566778899"))
        assertFalse(DeviceId.isValid("aabbccddeeff0011223344556677889z"))
    }
}
