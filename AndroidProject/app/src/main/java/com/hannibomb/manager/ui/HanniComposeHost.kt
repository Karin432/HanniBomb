package com.hannibomb.manager.ui

import androidx.compose.ui.platform.ComposeView
import com.hannibomb.manager.MainActivity

/** Java-friendly composition entry point used by the thin Android Activity host. */
object HanniComposeHost {
    @JvmStatic
    fun attach(view: ComposeView, activity: MainActivity) {
        view.setContent { HanniManagerApp(activity) }
    }
}
