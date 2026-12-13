package com.archieautomation.archiehome

import android.content.Context
import android.media.AudioAttributes
import android.media.MediaPlayer

/**
 * Satel keypad-style delay beeps.
 * Entry: two short / second. Exit: long every 3s, then short burst in final 10s.
 */
class AlarmDelayRinger(private val context: Context) {
    private var player: MediaPlayer? = null

    fun play(which: String, loop: Boolean, volume: Float = 1f) {
        stop()
        val res = when (which) {
            "entry" -> R.raw.alarm_delay_entry
            "fast" -> R.raw.alarm_delay_fast
            "double" -> R.raw.alarm_ack_double
            "triple" -> R.raw.alarm_ack_triple
            "armed" -> R.raw.alarm_armed_tone
            else -> R.raw.alarm_delay_slow
        }
        val created = MediaPlayer.create(context, res) ?: return
        created.setAudioAttributes(
            AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_ALARM)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build(),
        )
        created.isLooping = loop
        val v = volume.coerceIn(0f, 1f)
        if (v <= 0f) {
            created.release()
            return
        }
        created.setVolume(v, v)
        created.setOnCompletionListener {
            if (player == it) {
                player = null
                it.release()
            }
        }
        created.start()
        player = created
    }

    fun stop() {
        val current = player
        player = null
        if (current == null) return
        try {
            if (current.isPlaying) current.stop()
        } catch (_: Exception) {
        }
        try {
            current.release()
        } catch (_: Exception) {
        }
    }
}
