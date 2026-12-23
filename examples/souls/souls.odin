package platformer

import "core:fmt"
import "core:os"
import "core:log"
import "core:slice"
import "core:reflect"
import "base:runtime"
import "base:intrinsics"
import "../../aseprite"
import s "../../"

WORLD_W    :: 320
WORLD_H    :: 180
SCREEN_W   :: 1280
SCREEN_H   :: 720
GRAVITY    :: 500
MAX        :: 1000
SCENE      :: "game.scene"

PUSH_BACK_VEL :: 10

Rect :: s.Rect
Vec2 :: s.Vec2
p :: fmt.println

entities:      [dynamic]Entity
editor:        Editor_State = {on = true}
scene_loaded:  bool
g:             Game_State 

assets := #partial [Asset]Asset_Info{
    .Player = {
        path = "player.aseprite"
    },
    .Boss = {
        path = "boss.aseprite"
    }
}

Editor_State :: struct {
    entities:    [dynamic]Import_Entity,
    ui_ctx:      s.UI_Context,
    entity:      Import_Entity,
    tool:        Tool,
    asset:       Asset,
    on:          bool,
    cam:         s.Camera,
}

Tool :: enum {
    Edit,
    Polygon,
    Asset
}

Asset :: enum {
    None,
    Player,
    Boss
}

Asset_Info :: struct {
    path: string,
    sprite_sheet: Sprite_Sheet
}

Game_State :: struct {
    p1_index: u32
}

Import_Entity :: struct {
    using      rect: s.Rect,
    color:     s.Color,
    asset:     Asset,
    category:  Layer,
    mask:      bit_set[Layer],
}

Entity :: struct {
    using rect:        s.Rect,
    collision_offset:  [2]f32,
    collision_size:    [2]f32,
    velocity:          [2]f32,
    update:            proc(e: ^Entity, dt: f32),
    on_collision:      proc(e: ^Entity, e2: ^Entity),
    sprite_sheet:      ^Sprite_Sheet,
    transitions:       [Animation][4]Transition,
    anim_state:        Animation,
    frame:             u16,
    elapsed:           f32,
    color:             s.Color,
    category:          Layer,
    mask:              bit_set[Layer],
    on_ground:         bool,
    alive:             bool,
    flipped:           bool,
}

Animation :: enum {
    Idle,
    Run,
}

Sprite_Sheet :: struct {
    texture:  s.Texture,
    clips:    [Animation]Clip,
    frame_w:  u32,
    frame_h:  u32,
}

Clip :: struct {
    frames: []Frame,
    from, to: u16,
}

Frame :: struct {
    pivot:     Vec2,
    duration:  f32,
}

Transition :: struct {
	to:        Animation,
	condition: proc(e: Entity) -> bool,
}

Layer :: enum {
	Ground,
	Enemy,
	Player,
}

main :: proc() {
    context.logger = log.create_console_logger()
    s.init_window(SCREEN_W, SCREEN_H, "souls", {})

    for &info, key in assets {
        if key == .None do continue
        info.sprite_sheet = fill_sprite_sheet_from_asperite(info.path, context.allocator)
    }

    load_editor_scene(&editor.entities) // loading editor entites one time
    s.ui_init(&editor.ui_ctx)
    editor.cam = { zoom = 3 }

    for {
        if editor.on {
            scene_loaded = false
            step_editor() or_break
        }
        else {
            if !scene_loaded {
                clear(&entities)
                load_game_scene()
            }
            step_game() or_break
        }
    }
    end()
}

load_game_scene :: proc() {
    file_buf, err_read := os.read_entire_file(SCENE, context.allocator)
    for i := 0; i < len(file_buf); i += size_of(Import_Entity){
        e := (^Import_Entity)(raw_data(file_buf[i:]))^
        // here diffenete code i have to make a mapper from Import Entity to Entity
        new_entity := Entity{
            rect = e.rect,
            color = e.color,
            category = e.category,
            sprite_sheet = &assets[e.asset].sprite_sheet,
            mask    =  e.mask,
            alive = true
        }
        append(&entities, new_entity)
    }

    scene_loaded = true
}

load_editor_scene :: proc (entities: ^[dynamic]Import_Entity) {
    file_buf, err_read := os.read_entire_file(SCENE, context.allocator)
    for i := 0; i < len(file_buf); i += size_of(Import_Entity){
        e := (^Import_Entity)(raw_data(file_buf[i:]))^
        append(entities, e)
    }
}

fill_sprite_sheet_from_asperite :: proc(path: string, allocator := context.allocator) -> Sprite_Sheet {
    assert(len(path) > 0)
    aseprite := aseprite.load(path, context.temp_allocator)
    texture := s.upload_texture(aseprite.data, aseprite.w, aseprite.h)

    sprite_sheet := Sprite_Sheet{
        texture = texture,
        frame_w = aseprite.frame_w,
        frame_h = aseprite.frame_h,
    }

    // FIXME: frames have to survive for now maybe if i parse them to my own scene file i cant discard
    // but for now its heap_allocator
    for tag in aseprite.tags {
        frames := make([]Frame, (tag.to - tag.from) + 1, runtime.heap_allocator())
        slice.fill(frames, Frame{duration = 0.1})
        a, ok := reflect.enum_from_name(Animation, tag.name)
        sprite_sheet.clips[a] = {
            frames = frames,
            from = u16(tag.from),
            to = u16(tag.to)
        }
    }

    return sprite_sheet
}

init :: proc() {
    p_sprite_sheet := fill_sprite_sheet_from_asperite("player.aseprite", context.temp_allocator)

    // p_transitions := [Animation][4]Transition{
    //     .Idle = {
    //         0 = {
    //             to = .Run,
    //             condition = proc(e: Entity) -> bool {
    //                 return false
    //             }
    //         }
    //     },
    //     .Run  = {0 = {}}
    // }
    //
    // g.p1_index = add_entity({
    //     rect = {x = 140, y = 90, w = f32(p_sprite_sheet.frame_w), h = f32(p_sprite_sheet.frame_h)},
    //     color = s.WHITE,
    //     collision_offset = {-5, -20},
    //     collision_size = {10, 20},
    //     category = .Player,
    //     mask = {.Ground},
    //     sprite_sheet = p_sprite_sheet,
    //     anim_state = .Run,
    //     transitions = p_transitions,
    //     update = proc(e: ^Entity, dt: f32) {
    //         if s.is_key_down(.D) { 
    //             e.x += 200 * dt
    //             e.flipped = false
    //         }
    //         if s.is_key_down(.A) {
    //             e.x -= 200 * dt
    //             e.flipped = true
    //         }
    //
    //         if e.on_ground && s.is_key_pressed(.SPACE) {
    //             e.on_ground = false
    //             e.velocity.y -= 200
    //         }
    //     },
    //     on_collision = proc(e: ^Entity, e2: ^Entity) {
    //         #partial switch e2.category {
    //         case .Ground:
    //             e.on_ground = true
    //             e.velocity.y = 0
    //         break
    //         }
    //     }
    // })

    // add_entity({
    //     rect = { x = 180, y = 90, w = 20, h = 20 },
    //     color = s.WHITE,
    //     category = .Player,
    //     mask = {.Ground},
    //     update = proc(e: ^Entity, dt: f32) { },
    //     on_collision = proc(e: ^Entity, e2: ^Entity) {
    //     }
    // })

    // add_entity({
    //     rect = { x = 0, y = WORLD_H - 10, w = WORLD_W, h = 10 },
    //     color = s.WHITE,
    //     collision_offset = {0, 0},
    //     collision_size = {WORLD_W, 10},
    //     category = .Ground,
    //     mask = {.Player},
    //     update = proc(e: ^Entity, dt: f32) { },
    //     on_collision = proc(e: ^Entity, e2: ^Entity) { }
    // })
}

step_editor :: proc() -> bool {
    s.update() or_return

    // ---- LAYOUT ------------------------------------------------------------
    w := f32(s.get_window_width())
    h := f32(s.get_window_height())

    editor_w  := w*0.7
    ui_w      := w - editor_w
    world_vp  := s.Rect{0, 0, editor_w, h}
    panel_vp  := s.Rect{editor_w, 0, ui_w, h}

    mouse_pos      := s.get_mouse_position()
    cam_mouse      := s.screen_to_camera(mouse_pos, editor.cam)
    mouse_in_world := mouse_pos.x < editor_w
    editor.ui_ctx.mouse_pos = s.IVec2(s.screen_to_viewport(s.get_mouse_position(), panel_vp))

    // editor.cam = { zoom = min(w/WORLD_W, h/WORLD_H) }
    s.bind_wheel_counter(&editor.cam.zoom)

    // ---- INPUT: keyboard ---------------------------------------------------
    if s.is_key_pressed(.R) {
        editor.on = false
    }
    if s.is_key_pressed(.E) {
        editor.tool = .Edit
    }
    if s.is_key_pressed(.T) {
        editor.tool = .Polygon
        editor.entity.w = 10
        editor.entity.h = 10
    }
    if s.is_key_pressed(.C) {
        clear(&editor.entities)
        _ = os.write_entire_file(SCENE, nil)
    }

    if s.is_mouse_button_down(.MIDDLE) {
        editor.cam.offset += s.get_mouse_delta()
    }

    // ---- INPUT: panel ------------------------------------------------------
    s.begin_window(&editor.ui_ctx, "Editor", {0, 0, i32(ui_w), i32(h)})
    for info, key in assets {
        if s.ui_button(&editor.ui_ctx, reflect.enum_string(key)) {
            editor.tool = .Asset
            editor.asset = key
        }
    }

    // ---- INPUT: world ------------------------------------------------------
    if s.is_key_pressed(.S) {
        _ = os.write_entire_file(SCENE, ([^]u8)(raw_data(editor.entities))[:len(editor.entities) * size_of(Import_Entity)])
    }

    // if s.is_mouse_button_down(.LEFT) && editor.tool == .Edit && mouse_in_world {
    //     for &e in editor.entities {
    //         if s.point_in_rect_f32(cam_mouse, e.rect) {
    //             e.rect.x = cam_mouse.x - 3
    //             e.rect.y = cam_mouse.y - 3
    //         }
    //     }
    // }

    if s.is_mouse_button_pressed(.LEFT) && mouse_in_world {
        switch editor.tool {
        case .Edit: 
        case .Polygon:
            difference_x := i32(cam_mouse.x/10) * 10
            difference_y := i32(cam_mouse.y/10) * 10
            poly := Vec2{
                f32(difference_x),
                f32(difference_y)
            }
            new_entity := Import_Entity{
                rect  = s.rect_from_pos_size(poly, {10, 10}),
                color = s.WHITE
            }
            append(&editor.entities, new_entity)

        case .Asset:
            sp := assets[editor.asset].sprite_sheet
            new_entity := Import_Entity{
                rect  = s.get_rect_center_vec(cam_mouse, {f32(sp.frame_w), f32(sp.frame_h)}),
                asset = editor.asset,
                color = s.WHITE
            }
            append(&editor.entities, new_entity)
        }
    }

    // ---- DRAW: world -------------------------------------------------------
    s.set_viewport(world_vp)
    s.set_camera(editor.cam)
    s.clear_background(s.DARKGRAY)

    for e in editor.entities {
        if e.asset == .None {
            s.draw_rect(e.rect, s.WHITE)
            continue
        }

        sp := assets[e.asset].sprite_sheet
        s.draw_texture_fit(sp.texture, {0, 0, f32(sp.frame_w), f32(sp.frame_h)}, e.rect)
    }

    // PREVIEW of the current tool/asset
    switch editor.tool {
    case .Edit:
    case .Polygon:
        difference_x := i32(cam_mouse.x/10) * 10
        difference_y := i32(cam_mouse.y/10) * 10
        poly := Vec2{
            f32(difference_x),
            f32(difference_y)
        }
        s.draw_rect(s.rect_from_pos_size(poly, {10, 10}), s.WHITE)
    case .Asset:
        sp := assets[editor.asset].sprite_sheet
        s.draw_texture_fit(sp.texture, {0, 0, f32(sp.frame_w), f32(sp.frame_h)}, s.get_rect_center_vec(cam_mouse, {f32(sp.frame_w), f32(sp.frame_h)}))
    }

    // game camera outline
    s.draw_rect_outline({0, 0, WORLD_W, WORLD_H}, s.WHITE)

    // ---- DRAW: panel -------------------------------------------------------
    s.set_viewport(panel_vp)
    s.reset_camera()
    s.ui_draw(&editor.ui_ctx)

    s.present()
    return true
}

step_game :: proc() -> bool {
    s.update() or_return
    dt := s.get_delta_time()

    if s.is_key_pressed(.R) {
        editor.on = true
    }

    // 1. entity phsycis udpate
    // for &e in entities {
    //     if !e.alive do break
    //     e.update(&e, dt) 
    //     if e.category == .Player do apply_physics(&e, dt)
    // }

    // 2. collison check
    for &e, i in entities {
        if !e.alive do break;
        for &e2 in entities[i + 1:] {
            if !e2.alive do break;
            if e.category not_in e2.mask do continue
            e.on_ground = false
            collided := s.aabb(recompute_collision_box(e), recompute_collision_box(e2)) 
            if collided {
                e.on_collision(&e, &e2)
                // e.velocity.y -= overflow.y * PUSH_BACK_VEL * dt
            }
        }
    }

    //3. update animation
    for &e in entities {
        e.alive or_break
        #partial switch e.category  {
        case .Player:
            e.elapsed += dt
            for tran in e.transitions[e.anim_state] {
                if tran.condition == nil do break
                if tran.condition(e) {
                    e.anim_state = tran.to
                    e.frame = 0
                    e.elapsed = 0
                }
            }

            cur_clip := e.sprite_sheet.clips[e.anim_state]
            cur_frame := cur_clip.frames[e.frame]
            if e.elapsed >= cur_frame.duration {
                e.frame += 1
                e.elapsed = 0
                if e.frame > cur_clip.to - cur_clip.from {
                    e.frame = 0
                }
            }
        }
    }

    //4. draw
    w := f32(s.get_window_width())
    h := f32(s.get_window_height())

    scale := min(w/WORLD_W, h/WORLD_H)
    camera := s.Camera{
        zoom = scale
    }
    s.clear_background(s.DARKGRAY)
    s.set_camera(camera)

    s.draw_fps({0,0})

    for e in entities {
        e.alive or_break
        #partial switch e.category  {
        case .Player:
            cur_clip := e.sprite_sheet.clips[e.anim_state]
            cur_frame := cur_clip.frames[e.frame]

            flip: f32 = e.flipped ? -1 : 1
            frame_rec := Rect{f32(e.sprite_sheet.frame_w) * f32(e.frame + cur_clip.from), 0, f32(e.sprite_sheet.frame_w) * flip, f32(e.sprite_sheet.frame_h)}
            s.draw_texture_fit(e.sprite_sheet.texture, frame_rec, e.rect, {0, 0})
        case .Ground:
            s.draw_rect(e.rect, e.color)
        }
        // s.draw_rect_outline(recompute_collision_box(e), s.RED)
    }

    s.present()
    free_all(context.temp_allocator)
    return true
}

end :: proc() {
    s.close_window()
}

apply_physics :: proc(e: ^Entity, dt: f32) {
	if !e.on_ground do e.velocity.y += GRAVITY * dt
	// if abs(e.velocity.x) > 0 {
	// 	e.velocity.x *= 0.9
	// }
	// if abs(e.velocity.x) < 10 {
	// 	e.velocity.x = 0
	// }

	// e.x += e.velocity.x * dt
	e.y += e.velocity.y * dt
}

recompute_collision_box :: proc(e: Entity) -> s.Rect {
    return {e.x + e.collision_offset.x, e.y + e.collision_offset.y, e.collision_size.x, e.collision_size.y}
}
