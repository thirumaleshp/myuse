package com.myuse.myuse.widget

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class WidgetConfigActivityTest {
    private val own = "com.myuse.myuse"

    @Test
    fun `size follows the provider`() {
        assertEquals("small", widgetSizeFor(own, "com.myuse.myuse.widget.DevicesWidgetReceiver", own))
        assertEquals("wide", widgetSizeFor(own, "com.myuse.myuse.widget.DevicesPanelWidgetReceiver", own))
    }

    @Test
    fun `foreign or missing provider is rejected`() {
        assertNull(widgetSizeFor(null, null, own))
        assertNull(widgetSizeFor("com.evil", "com.myuse.myuse.widget.DevicesWidgetReceiver", own))
        assertNull(widgetSizeFor(own, "com.myuse.myuse.widget.Other", own))
    }
}
