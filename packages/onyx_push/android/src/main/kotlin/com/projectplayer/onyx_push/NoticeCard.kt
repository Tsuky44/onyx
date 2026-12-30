package com.projectplayer.onyx_push

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapShader
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.Typeface
import android.os.Build
import android.text.TextPaint
import android.text.TextUtils

/**
 * L'image d'une notification dépliée : l'affiche entière, et à sa droite le
 * parcours avec ses heures, puis les informations.
 *
 * Dessinée d'un bloc : Android limite une vue à nous à une palette de widgets
 * et à la hauteur d'une notification texte, alors qu'une image peut prendre
 * toute la place. Le titre et le message restent du vrai texte au-dessus.
 *
 * Android rogne en haut et en bas une image trop haute pour la place qui reste
 * sous le texte. La carte reste donc basse, et l'affiche, bien plus haute que
 * large, s'y pose entière sur un fond flou au lieu d'en remplir la largeur.
 */
internal class NoticeCard(private val context: Context) {
    // Trois pixels par point suffisent à un téléphone, et bornent la mémoire.
    private val scale = context.resources.displayMetrics.density.coerceIn(1.5f, 3f)

    /** L'affiche seule, au milieu, quand il n'y a rien à ajouter. */
    fun draw(poster: Bitmap, notice: Notice? = null): Bitmap {
        // Avant Android 12, la place est de la moitié de la largeur : les
        // informations n'y tiennent pas sous le parcours.
        val tall = Build.VERSION.SDK_INT >= Build.VERSION_CODES.S
        val steps = notice?.steps.orEmpty()
        val facts = if (tall || steps.isEmpty()) notice?.facts.orEmpty().take(2) else emptyList()
        val height = if (tall) HEIGHT else OLD_HEIGHT
        val card = Bitmap.createBitmap((WIDTH * scale).toInt(), (height * scale).toInt(), Bitmap.Config.ARGB_8888)
        val canvas = Canvas(card)
        canvas.scale(scale, scale)
        drawBackdrop(canvas, poster, height)

        val room = height - 2 * MARGIN
        val alone = steps.isEmpty() && facts.isEmpty()
        val shown = fitted(poster, WIDTH / 2, room)
        val left = if (alone) (WIDTH - shown.width()) / 2 else MARGIN
        shown.offsetTo(left, (height - shown.height()) / 2)
        drawWhole(canvas, poster, shown, 8f)
        if (alone) return card

        val start = shown.right + 16f
        val gap = if (steps.isEmpty() || facts.isEmpty()) 0f else GAP
        var top = (height - steps.size * STEP_HEIGHT - gap - facts.size * FACT_HEIGHT) / 2
        drawSteps(canvas, steps, notice?.progress, start, top)
        top += steps.size * STEP_HEIGHT + gap
        for (fact in facts) {
            drawFact(canvas, fact, start, top)
            top += FACT_HEIGHT
        }
        return card
    }

    /**
     * La vignette d'une notification repliée : l'affiche entière dans un carré
     * transparent. Android taille un carré dans ce qu'on lui donne, et couperait
     * le haut et le bas de l'affiche.
     */
    fun icon(poster: Bitmap): Bitmap {
        val side = (ICON * scale).toInt()
        val icon = Bitmap.createBitmap(side, side, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(icon)
        canvas.scale(scale, scale)
        val shown = fitted(poster, ICON, ICON)
        shown.offsetTo((ICON - shown.width()) / 2, (ICON - shown.height()) / 2)
        drawWhole(canvas, poster, shown, 5f)
        return icon
    }

    /** La plus grande taille de l'affiche, sans la déformer, dans la place donnée. */
    private fun fitted(poster: Bitmap, width: Float, height: Float): RectF {
        val ratio = minOf(width / poster.width, height / poster.height)
        return RectF(0f, 0f, poster.width * ratio, poster.height * ratio)
    }

    private fun drawWhole(canvas: Canvas, poster: Bitmap, into: RectF, radius: Float) {
        val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
        paint.shader = BitmapShader(poster, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP).apply {
            setLocalMatrix(
                Matrix().apply {
                    setRectToRect(
                        RectF(0f, 0f, poster.width.toFloat(), poster.height.toFloat()), into, Matrix.ScaleToFit.FILL,
                    )
                },
            )
        }
        canvas.drawRoundRect(into, radius, radius, paint)
    }

    /** Les couleurs de l'affiche, floues et assombries, sur toute la carte. */
    private fun drawBackdrop(canvas: Canvas, poster: Bitmap, height: Float) {
        canvas.drawColor(BACKGROUND)
        // Réduite par moitiés, puis agrandie de même : un flou sans RenderScript,
        // que les Android récents n'ont plus. Agrandie d'un coup, elle montrerait
        // ses carrés.
        var soft = poster
        while (soft.width > 16) {
            soft = Bitmap.createScaledBitmap(soft, soft.width / 2, maxOf(1, soft.height / 2), true)
        }
        while (soft.width < WIDTH) {
            soft = Bitmap.createScaledBitmap(soft, soft.width * 2, soft.height * 2, true)
        }
        val band = (soft.width * height / WIDTH).toInt().coerceIn(1, soft.height)
        val top = (soft.height - band) / 2
        canvas.drawBitmap(
            soft, Rect(0, top, soft.width, top + band), RectF(0f, 0f, WIDTH, height), Paint(Paint.FILTER_BITMAP_FLAG),
        )
        canvas.drawColor(VEIL)
    }

    /**
     * Une étape par ligne, son heure à droite. L'étape en cours y porte le
     * pourcentage : la barre, c'est Android qui la dessine, repliée comme dépliée.
     */
    private fun drawSteps(canvas: Canvas, steps: List<Notice.Step>, percent: Int?, start: Float, top: Float) {
        val x = start + 5f
        val line = Paint(Paint.ANTI_ALIAS_FLAG).apply { strokeWidth = 2f; strokeCap = Paint.Cap.ROUND }
        val dot = Paint(Paint.ANTI_ALIAS_FLAG)
        steps.forEachIndexed { index, step ->
            val y = top + STEP_HEIGHT * (index + 0.5f)
            if (index > 0) {
                line.color = if (step.state == STEP_DONE) DONE else IDLE
                canvas.drawLine(x, y - STEP_HEIGHT + 8f, x, y - 8f, line)
            }
            dot.color = when (step.state) {
                STEP_DONE -> DONE
                STEP_CURRENT -> CURRENT
                STEP_FAILED -> FAILED
                else -> IDLE
            }
            canvas.drawCircle(x, y, 4.5f, dot)
            val reached = step.state == STEP_DONE || step.state == STEP_CURRENT || step.state == STEP_FAILED
            val running = percent != null && step.state == STEP_CURRENT
            drawRow(
                canvas, step.label, if (running) "$percent %" else step.at.orEmpty(), x + 13f, y + 4.5f,
                text(12.5f, if (reached) Color.WHITE else MUTED, bold = reached),
                text(12.5f, if (running) Color.WHITE else MUTED, bold = running),
            )
        }
    }

    private fun drawFact(canvas: Canvas, fact: Notice.Fact, start: Float, top: Float) = drawRow(
        canvas, fact.label, fact.value, start, top + FACT_HEIGHT / 2 + 4.5f,
        text(12.5f, MUTED), text(12.5f, Color.WHITE, bold = true),
    )

    /** Un nom à gauche, sa valeur à droite, raccourcie si elle ne tient pas. */
    private fun drawRow(
        canvas: Canvas, name: String, value: String, start: Float, y: Float, left: TextPaint, right: TextPaint,
    ) {
        val end = WIDTH - MARGIN
        val label = TextUtils.ellipsize(name, left, end - start, TextUtils.TruncateAt.END).toString()
        canvas.drawText(label, start, y, left)
        val room = end - start - left.measureText(label) - 10f
        if (value.isEmpty() || room <= 0f) return
        right.textAlign = Paint.Align.RIGHT
        canvas.drawText(TextUtils.ellipsize(value, right, room, TextUtils.TruncateAt.END).toString(), end, y, right)
    }

    private fun text(size: Float, color: Int, bold: Boolean = false) = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
        textSize = size
        this.color = color
        typeface = if (bold) Typeface.DEFAULT_BOLD else Typeface.DEFAULT
    }

    /** En points, sur une carte de 360 de large. Les couleurs sont celles de l'app. */
    private companion object {
        const val WIDTH = 360f
        const val HEIGHT = 188f
        const val OLD_HEIGHT = 180f
        const val ICON = 64f
        const val MARGIN = 14f
        const val STEP_HEIGHT = 22f
        const val FACT_HEIGHT = 21f
        const val GAP = 8f
        const val VEIL = 0xB3101214.toInt()
        const val BACKGROUND = 0xFF151719.toInt()
        const val DONE = 0xFF30D158.toInt()
        const val CURRENT = 0xFF0A84FF.toInt()
        const val FAILED = 0xFFFF453A.toInt()
        const val IDLE = 0xFF4A4D50.toInt()
        const val MUTED = 0xFFA1A1A6.toInt()
    }
}
