package dev.utre.utre.widget

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.res.ColorStateList
import android.content.res.Configuration
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.RippleDrawable
import android.os.Build
import android.text.Editable
import android.text.InputType
import android.text.SpannableStringBuilder
import android.text.TextUtils
import android.text.TextWatcher
import android.text.style.ForegroundColorSpan
import android.text.style.StyleSpan
import android.widget.ImageButton
import android.widget.ImageView
import dev.utre.utre.R
import android.os.Bundle
import android.view.Gravity
import android.view.WindowManager
import android.view.inputmethod.EditorInfo
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.TextView
import dev.utre.utre.sync.SyncWorker
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import java.util.TimeZone

/**
 * The widget's **+**: a one-line dialog over the home screen, no app start. The task is
 * written through the core (so it syncs) into what the widget shows: the list or tag, what a
 * filter asks for, else the Inbox. No parsing, as in the app (plan/01).
 */
class QuickAddActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val source = Source(intent.getStringExtra(KIND) ?: "inbox", intent.getStringExtra(ID) ?: "")
        val dp = resources.displayMetrics.density
        fun px(v: Int) = (v * dp).toInt()

        val dark = resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK ==
            Configuration.UI_MODE_NIGHT_YES
        // The Soft style's colours (the widget's `Soft`, app/lib/desk/theme.dart).
        val panel = if (dark) 0xFF151821.toInt() else 0xFFF7F8FB.toInt()
        val card = if (dark) 0xFF1B1F2A.toInt() else 0xFFFFFFFF.toInt()
        val fg = if (dark) 0xFFE6E9F2.toInt() else 0xFF1F2433.toInt()
        val mute = if (dark) 0xFF8F97AD.toInt() else 0xFF7A8197.toInt()
        val accent = if (dark) 0xFF3CC9B5.toInt() else 0xFF12A594.toInt()
        val onAccent = if (dark) 0xFF0B2A26.toInt() else 0xFFFFFFFF.toInt()
        val border = if (dark) 0xFF2B3140.toInt() else 0xFFE1E5EE.toInt()

        fun shape(fill: Int, radius: Int, stroke: Int? = null) = GradientDrawable().apply {
            setColor(fill)
            cornerRadius = px(radius).toFloat()
            if (stroke != null) setStroke(px(1), stroke)
        }

        val input = EditText(this).apply {
            hint = "Task title"
            setHintTextColor(mute)
            setTextColor(fg)
            textSize = 16f
            setSingleLine()
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_CAP_SENTENCES
            imeOptions = EditorInfo.IME_ACTION_DONE
            setSelectAllOnFocus(true)
            setPadding(px(14), px(12), px(14), px(12))
            highlightColor = (accent and 0x00FFFFFF) or 0x55000000
            if (Build.VERSION.SDK_INT >= 29) {
                textCursorDrawable = GradientDrawable().apply {
                    setColor(accent)
                    setSize(px(2), 0)
                }
            }
            val idle = shape(card, 14, border)
            val focused = shape(card, 14, accent)
            background = idle
            setOnFocusChangeListener { _, has -> background = if (has) focused else idle }
        }
        // A round accent arrow; muted while the field is empty.
        val add = ImageButton(this).apply {
            setImageResource(R.drawable.ic_quick_add_send)
            setColorFilter(onAccent)
            scaleType = ImageView.ScaleType.CENTER
            contentDescription = "Add"
            background = RippleDrawable(
                ColorStateList.valueOf(0x33FFFFFF),
                shape(accent, 24),
                shape(0xFFFFFFFF.toInt(), 24),
            )
            isEnabled = false
            alpha = 0.4f
        }
        var submitted = false
        val submit = {
            val title = input.text.toString().trim()
            if (title.isEmpty()) {
                // Nothing to add: Enter on an empty field just closes the dialog.
                finish()
            } else if (!submitted) {
                // Enter on the keyboard and the button must not both add the task.
                submitted = true
                add.isEnabled = false
                val app = applicationContext
                // Not tied to this Activity: a rotation or a back press mustn't drop the redraw and sync.
                CoroutineScope(Dispatchers.IO).launch {
                    addTask(app, source, title)
                    TaskListWidget.refreshAll(app)
                    SyncWorker.syncSoon(app)
                }
                finish()
            }
        }
        add.setOnClickListener { submit() }
        input.setOnEditorActionListener { _, _, _ -> submit(); true }
        input.addTextChangedListener(object : TextWatcher {
            override fun afterTextChanged(s: Editable?) {
                val has = !s.isNullOrBlank() && !submitted
                add.isEnabled = has
                add.alpha = if (has) 1f else 0.4f
            }
            override fun beforeTextChanged(s: CharSequence?, st: Int, c: Int, a: Int) {}
            override fun onTextChanged(s: CharSequence?, st: Int, b: Int, c: Int) {}
        })

        val heading = TextView(this).apply {
            val name = intent.getStringExtra(NAME) ?: "Inbox"
            text = SpannableStringBuilder("Add to ").apply {
                setSpan(ForegroundColorSpan(mute), 0, length, 0)
                val from = length
                append(name)
                setSpan(ForegroundColorSpan(fg), from, length, 0)
                setSpan(StyleSpan(Typeface.BOLD), from, length, 0)
            }
            textSize = 15f
            maxLines = 1
            ellipsize = TextUtils.TruncateAt.END
        }
        val row = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            addView(input, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
            addView(add, LinearLayout.LayoutParams(px(48), px(48)).apply { leftMargin = px(10) })
        }
        setContentView(
            LinearLayout(this).apply {
                orientation = LinearLayout.VERTICAL
                background = shape(panel, 24)
                setPadding(px(20), px(20), px(20), px(20))
                addView(heading, LinearLayout.LayoutParams(
                    LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT,
                ).apply { bottomMargin = px(14) })
                addView(row)
            },
        )
        window.setLayout(
            (resources.displayMetrics.widthPixels * 0.92).toInt().coerceAtMost(px(480)),
            WindowManager.LayoutParams.WRAP_CONTENT,
        )
        window.setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_STATE_VISIBLE)
        input.requestFocus()
    }

    companion object {
        private const val KIND = "kind"
        private const val ID = "id"
        private const val NAME = "name"

        fun intent(context: Context, source: Source, name: String?): Intent =
            Intent(context, QuickAddActivity::class.java)
                .putExtra(KIND, source.kind)
                .putExtra(ID, source.id)
                .putExtra(NAME, name)
                // One distinct intent per widget source: Glance turns it into a PendingIntent.
                .setData(android.net.Uri.parse("utre://quickadd/${source.kind}/${source.id}"))
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)

        /** Add through the core; a deleted list, tag or filter falls back to the Inbox. */
        fun addTask(context: Context, source: Source, title: String) {
            val db = UtreCore.db(context)
            val zone = TimeZone.getDefault().id
            try {
                db.addIn(source.kind, source.id, title, zone)
            } catch (e: Exception) {
                db.addIn(Source.INBOX.kind, Source.INBOX.id, title, zone)
            }
        }
    }
}
