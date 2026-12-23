package sopl

import "core:fmt"
import "core:bytes"
import "core:math/linalg"

DEFAULT_FONT_COLUMNS :: 16
DEFAULT_FONT_ROWS    :: 8
DEFAULT_FONT_HEIGHT  :: 12
DEFAULT_FONT_WIDTH   :: 6

UI_COMMAND_MAX :: 256

default_style := Style{
    padding = 5,
    title_height = 24,
    item_size = { 68, 24 },
    font_size = 2,
    spacing = 4,
	colors = {
		.TEXT         = {230, 230, 230, 255},
		.SELECTION_BG = {90,  90,  90,  255},
		.BORDER       = {25,  25,  25,  255},
		.WINDOW_BG    = {50,  50,  50,  255},
		.TITLE_BG     = {25,  25,  25,  255},
		.TITLE_TEXT   = {240, 240, 240, 255},
		.PANEL_BG     = {0,   0,   0,   0  },
		.BUTTON       = {75,  75,  75,  255},
		.BUTTON_HOVER = {95,  95,  95,  255},
		.BUTTON_FOCUS = {115, 115, 115, 255},
		.BASE         = {30,  30,  30,  255},
		.BASE_HOVER   = {35,  35,  35,  255},
		.BASE_FOCUS   = {40,  40,  40,  255},
		.SCROLL_BASE  = {43,  43,  43,  255},
		.SCROLL_THUMB = {30,  30,  30,  255},
	},
}

Color_Type :: enum u32 {
	TEXT,
	SELECTION_BG,
	BORDER,
	WINDOW_BG,
	TITLE_BG,
	TITLE_TEXT,
	PANEL_BG,
	BUTTON,
	BUTTON_HOVER = BUTTON+1,
	BUTTON_FOCUS = BUTTON+2,
	BASE,
	BASE_HOVER = BASE+1,
	BASE_FOCUS = BASE+2,
	SCROLL_BASE,
	SCROLL_THUMB,
}

UI_Context :: struct {
    mouse_pos:  IVec2,
    layout:     Layout,
    ctn:        Container,
    cmds:       [UI_COMMAND_MAX]UI_Command,
    cmd_count:  u8,
    style:      Style
}

Style :: struct {
    title_height:  i32,
    font_size:     u32,
    item_size:     IVec2,
    spacing:       i32,
    padding:       i32,
    colors:        [Color_Type]Color,
}

UI_Command :: union {
    Draw_Rect,
    Draw_Text,
}

Draw_Rect :: struct {
    rect:     IRect,
    color:    Color_Type,
    outline:  bool
}

Draw_Text :: struct {
    text:       string,
    pos:        IVec2,
    font_size:  u32,
    color:      Color_Type
}

Container :: struct {
    using rect: IRect
}

Layout :: struct {
    cursor: IVec2,
    offset: IVec2
}

ui_init :: proc(ctx: ^UI_Context) {
    assert(ctx != nil)
    ctx.style = default_style
}

begin_window :: proc(ctx: ^UI_Context, title: string, rect: IRect) {
    cmd_append(ctx, {rect, .WINDOW_BG, true})

    style := ctx.style
    padding := style.padding
    rect := rect
    rect.h = style.title_height + padding*2
    cmd_append(ctx, {rect, .TITLE_BG, false})

    text_pos := IVec2{rect.x + padding, rect.y + padding}
    cmd_append(ctx, {title, text_pos, ctx.style.font_size, .TITLE_TEXT})

    ctx.ctn.rect = rect
    ctx.layout.cursor = IVec2{rect.x + padding, rect.y + style.title_height + padding*2}
}

ui_button :: proc(ctx: ^UI_Context, text: string) -> bool {
    rect := next_layout(ctx)
    collided := point_in_rect_i32(ctx.mouse_pos, rect)

    switch {
    case collided && is_mouse_button_down(.LEFT): cmd_append(ctx, {rect, .BUTTON_FOCUS, true})
    case collided: cmd_append(ctx, {rect, .BUTTON_HOVER, true})
    case: cmd_append(ctx, {rect, .BUTTON, true})
    }

    // Getting the ceneter of the button to place the text
    text_size := IVec2(get_text_size(int(ctx.style.font_size), len(text)))
    text_pos := IVec2{rect.x + rect.w/2 - text_size.x/2, rect.y + rect.h/2 - text_size.y/2}
    cmd_append(ctx, {text, text_pos, ctx.style.font_size, .TEXT})

    is_mouse_button_released(.LEFT) or_return
    return collided
}

// TODO: Label next to the checkbox
ui_checkbox :: proc(ctx: ^UI_Context, label: string, state: ^bool) {
    rect := next_layout(ctx)
    collided := point_in_rect_i32(ctx.mouse_pos, rect)
    box := rect
    box.w = rect.h

    text_size := IVec2(get_text_size(int(ctx.style.font_size), len(label)))
    text_pos := IVec2{rect.x + box.w + ctx.style.spacing, rect.y + rect.h/2 - text_size.y/2}
    cmd_append(ctx, {label, text_pos, ctx.style.font_size, .TEXT})

    switch {
    case collided: cmd_append(ctx, {box, .BASE_FOCUS, true})
    case: cmd_append(ctx, {box, .BASE, true})
    }

    if collided && is_mouse_button_released(.LEFT) do state^ = !state^
    if state^ do cmd_append(ctx, {{box.x + box.w/4, box.y + box.h/4, box.w/2, box.h/2}, .TEXT, false})
}

next_layout :: proc(ctx: ^UI_Context) -> (res: IRect) {
    style := ctx.style
    padding := style.padding
    w := ctx.ctn.w - padding*2
    layout := &ctx.layout

    res = {layout.cursor.x, layout.cursor.y + style.spacing, w, style.item_size.y + (padding*2)}
    layout.cursor.y += style.item_size.y + padding*2 + style.spacing

    return res
}

// ui_texture_button :: proc(tex: Texture, rect, src: Rect) -> bool {
//     mouse_pos := get_mouse_position_adjusted()
//     collided := point_in_rect(mouse_pos, rect)
//
//     hover_alpha := color.a
//     if collided do hover_alpha = 126
//
//     is_mouse_button_pressed(.LEFT) or_return
//     return collided
// }

/*
    The input width is based on the text_buf lenght
*/
ui_input :: proc(pos: Vec2, height: f32, text_buf: []u8) -> int {
    font_scale := u32(height/12)
    text_size := get_text_size(int(font_scale), len(text_buf))
    mouse_pos := get_mouse_position_adjusted()

    // the font_scale add is to add single pixel at the back of the input
    input_rect := Rect{pos.x, pos.y, text_size.x + f32(font_scale), height}
    collided := point_in_rect_f32(mouse_pos, input_rect)
    draw_rect(input_rect, GRAY)

    text_count := bytes.index_byte(text_buf, 0)
    if text_count == -1 do text_count = len(text_buf)
    draw_text(string(text_buf[:text_count]), {pos.x, pos.y}, font_scale)

    if !collided { stop_text_input(); return text_count}
    start_text_input()
    char := get_char_pressed()

    if is_key_pressed(.BACKSPACE) && text_count != 0 {
        text_buf[text_count - 1] = 0
    }

    if text_count < len(text_buf) {
        ticks := int(get_ticks() * 2)
        if ticks % 2 == 0 {
            draw_rect({
                pos.x + f32(DEFAULT_FONT_WIDTH * font_scale) * f32(text_count), pos.y + height - text_size.y/8,
                f32(DEFAULT_FONT_WIDTH * font_scale),
                text_size.y/8
            }, WHITE)
        }

        text_buf[text_count] = char
    }
    return text_count
}

ui_draw :: proc(ctx: ^UI_Context) {
    for cmd in ctx.cmds[:ctx.cmd_count] {
        switch c in cmd {
            case Draw_Rect:
                draw_rect(to_rect(c.rect), ctx.style.colors[c.color])
                if c.outline do draw_rect_outline(to_rect(c.rect), ctx.style.colors[.BORDER])
            case Draw_Text:
                draw_text(c.text, linalg.array_cast(c.pos, f32), c.font_size, ctx.style.colors[c.color])
        }
    }
    ctx.cmd_count = 0
}

show_center :: proc() {
    w := f32(get_window_width())
    h := f32(get_window_height())

    draw_rect({w/2 - 1, 0, 2, h}, WHITE)
    draw_rect({0, h/2 - 1, w, 2}, WHITE)
}

@private
cmd_append :: proc (ctx: ^UI_Context, cmd: UI_Command) {
    ctx.cmds[ctx.cmd_count] = cmd
    ctx.cmd_count += 1
}
