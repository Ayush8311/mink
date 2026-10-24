package com.ayush8311.habit.ui.sheets

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.error
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.ayush8311.habit.ui.theme.Mink
import com.ayush8311.habit.ui.theme.MinkType
import kotlinx.coroutines.delay

/** A labelled text field in MINK's style (filled, rounded, optional counter and error). */
@Composable
fun MinkTextField(
    value: String,
    onValueChange: (String) -> Unit,
    label: String?,
    placeholder: String,
    modifier: Modifier = Modifier,
    maxLength: Int? = null,
    error: String? = null,
    singleLine: Boolean = true,
    minLines: Int = 1,
    autoFocus: Boolean = false,
    optional: Boolean = false,
    keyboardType: KeyboardType = KeyboardType.Text,
    password: Boolean = false,
    imeAction: ImeAction = ImeAction.Done,
    onImeAction: (() -> Unit)? = null,
    capitalization: KeyboardCapitalization = KeyboardCapitalization.Sentences,
) {
    val colors = Mink.colors
    val focus = remember { FocusRequester() }
    if (autoFocus) {
        // After the sheet has settled, so the keyboard never resizes it mid-entrance.
        LaunchedEffect(Unit) {
            delay(280)
            runCatching { focus.requestFocus() }
        }
    }
    Column(modifier.fillMaxWidth()) {
        if (label != null) {
            Row(Modifier.padding(start = 4.dp, bottom = 6.dp)) {
                Text(label, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = colors.text2)
                if (optional) Text("  Optional", fontSize = 12.sp, color = colors.text3)
            }
        }
        Box(
            Modifier
                .fillMaxWidth()
                .heightIn(min = 48.dp)
                .clip(RoundedCornerShape(12.dp))
                .background(colors.fill)
                .then(if (error != null) Modifier.border(1.5.dp, colors.danger, RoundedCornerShape(12.dp)) else Modifier)
                .padding(horizontal = 14.dp, vertical = 12.dp),
            contentAlignment = Alignment.CenterStart,
        ) {
            if (value.isEmpty()) Text(placeholder, style = MinkType.body, color = colors.text3)
            Row(verticalAlignment = Alignment.CenterVertically) {
                BasicTextField(
                    value = value,
                    onValueChange = { onValueChange(if (maxLength != null) it.take(maxLength) else it) },
                    singleLine = singleLine,
                    minLines = minLines,
                    textStyle = MinkType.body.copy(color = colors.text),
                    cursorBrush = SolidColor(colors.accent),
                    visualTransformation = if (password) PasswordVisualTransformation() else VisualTransformation.None,
                    keyboardOptions = KeyboardOptions(
                        capitalization = if (password || keyboardType == KeyboardType.Email) KeyboardCapitalization.None else capitalization,
                        keyboardType = if (password) KeyboardType.Password else keyboardType,
                        imeAction = imeAction,
                        autoCorrectEnabled = !password && keyboardType != KeyboardType.Email,
                    ),
                    keyboardActions = KeyboardActions(onAny = { onImeAction?.invoke() }),
                    modifier = Modifier
                        .weight(1f)
                        .focusRequester(focus)
                        .semantics {
                            contentDescription = label ?: placeholder
                            if (error != null) error(error)
                        },
                )
                if (maxLength != null && singleLine) {
                    Text("${value.trim().length}/$maxLength", fontSize = 12.sp, color = colors.text3, modifier = Modifier.padding(start = 8.dp))
                }
            }
        }
        if (error != null) Text(error, fontSize = 13.sp, color = colors.danger, modifier = Modifier.padding(start = 4.dp, top = 6.dp))
    }
}

/** A selectable pill (priority, list, schedule day). */
@Composable
fun Chip(
    text: String,
    selected: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    selectedBg: Color = Mink.colors.accentSoft,
    selectedFg: Color = Mink.colors.accentText,
    role: Role = Role.RadioButton,
) {
    val colors = Mink.colors
    Box(
        modifier
            .heightIn(min = 40.dp)
            .clip(CircleShape)
            .background(if (selected) selectedBg else colors.fill)
            .then(if (selected) Modifier.border(1.5.dp, selectedFg.copy(alpha = 0.55f), CircleShape) else Modifier)
            .clickable(role = role, onClick = onClick)
            .padding(horizontal = 16.dp)
            .semantics { contentDescription = text + if (selected) ", selected" else "" },
        contentAlignment = Alignment.Center,
    ) {
        Text(text, style = TextStyle(fontSize = 14.sp, fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Medium), color = if (selected) selectedFg else colors.text2)
    }
}

@Composable
fun FieldLabel(text: String, optional: Boolean = false, trailing: String? = null) {
    val colors = Mink.colors
    Row(Modifier.fillMaxWidth().padding(start = 4.dp, bottom = 8.dp), horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
        Text(text, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = colors.text2)
        if (optional) Text("Optional", fontSize = 12.sp, color = colors.text3)
        if (trailing != null) Text(trailing, fontSize = 12.sp, color = colors.text3, modifier = Modifier.weight(1f))
    }
}
