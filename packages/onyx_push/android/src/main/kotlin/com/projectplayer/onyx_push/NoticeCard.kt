package com.projectplayer.onyx_push

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.Typeface
import android.os.Build
import android.text.TextPaint
import android.text.TextUtils

/**
 * L'image d'une notification dépliée : la grande affiche qui se fond au noir,
 * le parcours avec ses heures, puis les informations.
 *
 * Dessinée d'un bloc : Android limite une vue à nous à une palette de widgets
 * et à la hauteur d'une notification texte, alors qu'une image peut prendre
 * toute la place. Le titre et le message restent du vrai texte au-dessus.
 */
internal class NoticeCard(private val context: Context) {
    /** L'affiche seule quand il n'y a rien à ajouter. */
    fun draw(notice: Notice, poster: Bitmap): Bitmap {
        // Avant Android 12, une image plus haute que la moitié de sa largeur est
        // rognée en haut et en bas : les informations y passeraient.
        val tall = Build.VERSION.SDK_INT >= Build.VERSION_CODES.S
        val facts = if (tall) notice.facts.take(2) else emptyList()
        val details = (if (notice.steps.isEmpty()) 0f else STEPS_HEIGHT) +
            (if (notice.progress == null) 0f else PROGRESS_HEIGHT) + facts.size * FACT_HEIGHT
        val height = if (tall) maxOf(MIN_HEIGHT, POSTER_HEIGHT + details) else MIN_HEIGHT
        // Trois pixels par point suffisent à un téléphone, et bornent la mémoire.
        val scale = context.resources.displayMetrics.density.coerceIn(1.5f, 3f)
        val card = Bitmap.createBitmap((WIDTH * scale).toInt(), (height * scale).toInt(), Bitmap.Config.ARGB_8888)
        val canvas = Canvas(card)
        canvas.scale(scale, scale)
        canvas.drawColor(BACKGROUND)
        drawPoster(canvas, poster, if (details == 0f) height else height - details * 0.55f, details > 0f)
        var top = height - details
        if (notice.steps.isNotEmpty()) {
            drawSteps(canvas, notice.steps, top)
            top += STEPS_HEIGHT
        }
        notice.progress?.let {
            drawProgress(canvas, it, top)
            top += PROGRESS_HEIGHT
        }
        for (fact in facts) {
            drawFact(canvas, fact, top)
            top += FACT_HEIGHT
        }
        return card
    }

    /** La bande haute de l'affiche, où sont les visages, sur toute la largeur. */
    private fun drawPoster(canvas: Canvas, poster: Bitmap, height: Float, fade: Boolean) {
        val band = (poster.width * height / WIDTH).toInt().coerceIn(1, poster.height)
        val top = ((poster.height - band) * 0.28f).toInt()
        canvas.drawBitmap(
            poster, Rect(0, top, poster.width, top + band), RectF(0f, 0f, WIDTH, height),
            Paint(Paint.FILTER_BITMAP_FLAG),
        )
        if (!fade) return
        val shade = Paint()
        shade.shader = LinearGradient(
            0f, height * 0.35f, 0f, height, BACKGROUND and 0x00FFFFFF, BACKGROUND, Shader.TileMode.CLAMP,
        )
        canvas.drawRect(0f, height * 0.35f, WIDTH, height + 1f, shade)
    }

    private fun drawSteps(canvas: Canvas, steps: List<Notice.Step>, top: Float) {
        val column = (WIDTH - 2 * MARGIN) / steps.size
        val y = top + 12f
        val line = Paint(Paint.ANTI_ALIAS_FLAG).apply { strokeWidth = 2.5f; strokeCap = Paint.Cap.ROUND }
        val dot = Paint(Paint.ANTI_ALIAS_FLAG)
        steps.forEachIndexed { index, step ->
            val x = MARGIN + column * (index + 0.5f)
            if (index > 0) {
                line.color = if (step.state == STEP_DONE) DONE else IDLE
                canvas.drawLine(x - column + 10f, y, x - 10f, y, line)
            }
            dot.color = when (step.state) {
                STEP_DONE -> DONE
                STEP_CURRENT -> CURRENT
                STEP_FAILED -> FAILED
                else -> IDLE
            }
            canvas.drawCircle(x, y, 5.5f, dot)
            val reached = step.state == STEP_DONE || step.state == STEP_CURRENT || step.state == STEP_FAILED
            centered(canvas, step.label, x, y + 21f, column, text(11f, if (reached) Color.WHITE else MUTED, bold = reached))
            step.at?.let { centered(canvas, it, x, y + 35f, column, text(11f, MUTED)) }
        }
    }

    private fun drawProgress(canvas: Canvas, percent: Int, top: Float) {
        val y = top + 8f
        val bar = Paint(Paint.ANTI_ALIAS_FLAG).apply { strokeWidth = 5f; strokeCap = Paint.Cap.ROUND }
        val label = text(12f, Color.WHITE, bold = true)
        val end = WIDTH - MARGIN - 46f
        bar.color = IDLE
        canvas.drawLine(MARGIN, y, end, y, bar)
        bar.color = CURRENT
        canvas.drawLine(MARGIN, y, MARGIN + (end - MARGIN) * percent / 100f, y, bar)
        label.textAlign = Paint.Align.RIGHT
        canvas.drawText("$percent %", WIDTH - MARGIN, y + 4f, label)
    }

    private fun drawFact(canvas: Canvas, fact: Notice.Fact, top: Float) {
        val y = top + 16f
        val name = text(12.5f, MUTED)
        canvas.drawText(fact.label, MARGIN, y, name)
        val value = text(12.5f, Color.WHITE, bold = true)
        val room = WIDTH - 2 * MARGIN - name.measureText(fact.label) - 16f
        val shown = TextUtils.ellipsize(fact.value, value, room, TextUtils.TruncateAt.END).toString()
        value.textAlign = Paint.Align.RIGHT
        canvas.drawText(shown, WIDTH - MARGIN, y, value)
    }

    private fun centered(canvas: Canvas, label: String, x: Float, y: Float, room: Float, paint: TextPaint) {
        val shown = TextUtils.ellipsize(label, paint, room - 2f, TextUtils.TruncateAt.END).toString()
        paint.textAlign = Paint.Align.CENTER
        canvas.drawText(shown, x, y, paint)
    }

    private fun text(size: Float, color: Int, bold: Boolean = false) = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
        textSize = size
        this.color = color
        typeface = if (bold) Typeface.DEFAULT_BOLD else Typeface.DEFAULT
    }

    /** En points, sur une carte de 360 de large. Les couleurs sont celles de l'app. */
    private companion object {
        const val WIDTH = 360f
        const val MIN_HEIGHT = 180f
        const val POSTER_HEIGHT = 120f
        const val MARGIN = 16f
        const val STEPS_HEIGHT = 58f
        const val PROGRESS_HEIGHT = 22f
        const val FACT_HEIGHT = 25f
        const val BACKGROUND = 0xFF151719.toInt()
        const val DONE = 0xFF30D158.toInt()
        const val CURRENT = 0xFF0A84FF.toInt()
        const val FAILED = 0xFFFF453A.toInt()
        const val IDLE = 0xFF4A4D50.toInt()
        const val MUTED = 0xFFA1A1A6.toInt()
    }
}
