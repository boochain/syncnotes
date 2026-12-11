package com.frec86.syncnotes

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.widget.RemoteViews
import java.io.File

/// Home-screen (and keyguard-capable) snapshot. It reads a text file the
/// Flutter side writes. It does not read the device calendar.
class NotesWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        val text = readSnapshot(context)
        for (id in ids) {
            val views = RemoteViews(context.packageName, R.layout.syncnotes_widget)
            views.setTextViewText(R.id.widget_text, text)
            manager.updateAppWidget(id, views)
        }
    }

    companion object {
        fun readSnapshot(context: Context): String {
            val file = File(context.filesDir, "widget.txt")
            val text = if (file.exists()) file.readText().trim() else ""
            return if (text.isEmpty()) "打开 SyncNotes" else text
        }

        fun publish(context: Context, text: String) {
            File(context.filesDir, "widget.txt").writeText(text)
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(
                android.content.ComponentName(context, NotesWidget::class.java),
            )
            if (ids.isNotEmpty()) {
                NotesWidget().onUpdate(context, manager, ids)
            }
        }
    }
}
