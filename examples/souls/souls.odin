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

E_Handle :: u32
Rect :: s.Rect
Vec2 :: s.Vec2
p :: fmt.println

entities:  [dynamic]Entity
g:         Game_State 
editor:    Editor_State = {on = true}

Editor_State :: struct {
    entities:    [dynamic]Import_Entity,
    prev_count:  int,
    on:          bool
}

Game_State :: struct {
    p1_index: u32
}

Import_Entity :: struct {
    using      rect: s.Rect,
    color:     s.Color,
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
    sprite_sheet:      Sprite_Sheet,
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

scene_loaded: bool
main :: proc() {
    context.logger = log.create_console_logger()

    s.init_window(SCREEN_W, SCREEN_H, "sopl", {})
    load_scene(&editor.entities) // loading editor entites one time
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
        bad_boy := Entity{
            rect = e.rect,
            color = e.color,
            category = e.category,
            mask    =  e.mask,
            alive = true
        }
        append(&entities, bad_boy)
    }

    scene_loaded = true
}

load_scene :: proc (entities: ^[dynamic]$T) {
    file_buf, err_read := os.read_entire_file(SCENE, context.allocator)
    for i := 0; i < len(file_buf); i += size_of(T){
        e := (^T)(raw_data(file_buf[i:]))^
        append(entities, e)
    }
}

fill_sprite_sheet_from_asperite :: proc(path: string, allocator := context.allocator) -> Sprite_Sheet {
    aseprite := aseprite.load(path, context.temp_allocator)
    texture := s.upload_texture(aseprite.data, aseprite.w, aseprite.h)

    sprite_sheet := Sprite_Sheet{
        texture = texture,
        frame_w = aseprite.frame_w,
        frame_h = aseprite.frame_h,
    }

    // frames have to survive for now maybe if i parse them to my own scene file i cant discard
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

    if s.is_key_pressed(.R) {
        editor.on = false
    }

    w := f32(s.get_window_width())
    h := f32(s.get_window_height())
    editor.prev_count = len(editor.entities)

    // EDITOR
    s.set_camera({ zoom = f32(min(u32(w)/WORLD_W, u32(h)/WORLD_H))})
    mouse_pos := s.get_mouse_position()

    if s.is_mouse_button_pressed() {
        new_e := Import_Entity{
            rect = {mouse_pos.x, mouse_pos.y, 10, 10},
            color = s.WHITE
        }
        append(&editor.entities, new_e)
    }
    if len(editor.entities) > editor.prev_count {
        _ = os.write_entire_file(SCENE, ([^]u8)(raw_data(editor.entities))[:len(editor.entities) * size_of(Import_Entity)])
    }

    editor_w := w*0.7
    s.set_viewport({0, 0, editor_w, h})
    s.clear_background(s.DARKGRAY)
    s.draw_rect(mouse_pos, {10, 10}, s.WHITE)

    for e in editor.entities {
        s.draw_rect(e.rect, s.WHITE)
    }

    // UI
    s.reset_camera()
    ui_w := w - editor_w
    s.set_viewport({editor_w, 0, ui_w, h})
    s.draw_rect({0, 0, ui_w, h}, s.GRAY)

    if s.gui_button({0, 0, 100, 100}, "Clear", s.BLUE) {
        clear(&editor.entities)
        _ = os.write_entire_file(SCENE, nil)
    }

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
            collided, overflow := s.aabb(recompute_collision_box(e), recompute_collision_box(e2)) 
            if collided {
                e.on_collision(&e, &e2)
                e.velocity.y -= overflow.y * PUSH_BACK_VEL * dt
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
        // s.draw_rectangle_outline(recompute_collision_box(e), s.RED)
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
