package aseprite

import "core:fmt"
import "core:os"
import "core:bytes"
import "core:compress/zlib"
import "base:runtime"

Header :: struct #packed {
    size:           u32le,
    _:              u16le,
    frames:         u16le,
    w, h:           u16le,
    collor_depth:   u16le,
    _:              [114]u8
}

Frame :: struct #packed {
    size:      u32le,
    _:         [8]u8,
    n_chunks:  u32le,
}

Chunk_Header :: struct #packed {
    size:       u32le,
    type:       Chunk_Type,
}

Chunk_Type :: enum u16le {
    Old        = 0x0004,
    Old2       = 0x0011,
    Layer      = 0x2004,
    Cel        = 0x2005,
    Cel_Extra  = 0x2006,
    Color      = 0x2007,
    Tags       = 0x2018,
    User_Data  = 0x2020,
    Slice      = 0x2022
}

Color_Chunk :: struct #packed {
    type:   u16le,
    flags:  u16le,
    _:      [12]u8
}

Old_Chunk :: struct #packed {
    n_packets: u16le,
    _: [8]u8
}

Tag_Chunk :: struct #packed {
    n_tags: u16le,
    _: [8]u8,
}

Tag :: struct {
    from, to: u16le,
    name: string
}

Slice_Key :: struct {
    frame_n: u32le,
    x: i32le,
    y: i32le,
    w: u32le,
    h: u32le
}
Slice_Key_Flag_1 :: struct {
    using key: Slice_Key,
    center_x:  i32le,
    center_y:  i32le,
    center_w:  u32le,
    center_h:  u32le
}
Slice_Key_Flag_2 :: struct {
    using key: Slice_Key,
    pivot_x: i32le,
    pivot_y: i32le
}

Aseprite :: struct {
    data:         []u8,
    frame_w:      u32, 
    frame_h:      u32,
    width:        u32,
    height:       u32,
    frame_count:  u32,
    hurtbox:      [4]f32,
    hitbox:       [4]f32,
    pivot_x:      i32,
    pivot_y:      i32,
    tags:         []Tag,
}


bytes_to :: proc($T: typeid, bytes: []u8) -> ^T {
    return (^T)(raw_data(bytes))
}

load :: proc(path: string, allocator := context.allocator) -> Aseprite {
    file_buf, err := os.read_entire_file(path, runtime.heap_allocator())
    defer free(raw_data(file_buf))

    header := bytes_to(Header, file_buf)
    cursor := u32le(size_of(Header))
    frame_size := u32(header.w) * u32(header.h) * 4
    sprite_sheet := make([]u8, frame_size * u32(header.frames), allocator)
    cur_frame_col: int
    tags: []Tag

    for _ in 0..<header.frames {
        frame := bytes_to(Frame, file_buf[cursor:])
        cursor += size_of(Frame)

        for _ in 0..<frame.n_chunks {
            chunk_header := bytes_to(Chunk_Header, file_buf[cursor:])
            c := cursor + size_of(Chunk_Header)

            #partial switch chunk_header.type {
            case .Slice:
                n_keys := bytes_to(u32le, file_buf[c:])^
                c += 4
                flags := bytes_to(u32le, file_buf[c:])^
                c += 8 // reserved + flags
                n_bytes := u32le(bytes_to(u16le, file_buf[c:])^)
                c += 2
                name := file_buf[c:c+n_bytes]
                c += n_bytes
                fmt.println("number of keys:", n_keys)

                flag_bit0 := flags & 1 == 1
                flag_bit1 := flags >> 1 == 1

                for _ in 0..<n_keys {
                    if flag_bit1 {
                        pivot := bytes_to(Slice_Key_Flag_2, file_buf[c:])^
                        _ = pivot
                    }
                }

            case .Cel:
                layer_index := bytes_to(i16, file_buf[c:])^
                x := bytes_to(i16, file_buf[c+2:])^
                y := bytes_to(i16, file_buf[c+4:])^
                c += 7
                cell_type := bytes_to(u16le, file_buf[c:])^
                if cell_type == 2 {
                    c += 9 // ignore until w and h
                    w := bytes_to(u16le, file_buf[c:])^
                    c += 2
                    h := bytes_to(u16le, file_buf[c:])^
                    c += 2

                    pixel_array_size := int(w) * int(h) * 4
                    buf: bytes.Buffer
                    err := zlib.inflate_from_byte_array(file_buf[c:cursor+chunk_header.size], &buf, false, pixel_array_size)
                    if err != nil do fmt.println("Buffer could't be inflated", err)

                    sheet_stride := int(header.w) * int(header.frames) * 4
                    cel_stride := int(w) * 4
                    col_start := int(x) * 4 + cur_frame_col
                    row_start := sheet_stride * int(y) 

                    for v, i in buf.buf {
                        if i != 0 && i%cel_stride == 0 {
                            row_start += sheet_stride
                        }
                        sprite_sheet[row_start + col_start + i%cel_stride] = v
                    }

                    cur_frame_col += int(header.w) * 4
                }

            case .Tags:
                tag_chunk := bytes_to(Tag_Chunk, file_buf[c:])
                c += size_of(Tag_Chunk)
                tags = make([]Tag, tag_chunk.n_tags, allocator)

                for _, i in 0..<tag_chunk.n_tags {
                    from := bytes_to(u16le, file_buf[c:])^
                    c += 2
                    to := bytes_to(u16le, file_buf[c:])^
                    c += 2
                    c += 13 // ignore most of the tag chunk

                    tag_length := u32le((bytes_to(u16le, file_buf[c:]))^)
                    c += 2
                    tag_name := make([]u8, tag_length, allocator)
                    copy(tag_name, file_buf[c:c+tag_length])
                    c += tag_length

                    tags[i] = {
                        from = from,
                        to = to, 
                        name = string(tag_name)
                    }
                }
            }

            cursor += chunk_header.size // Adding whole chunk size to cursor
        }
    }

    return {
        data = sprite_sheet,
        frame_w = u32(header.w),
        frame_h = u32(header.h),
        width = u32(header.w) * u32(header.frames),
        height = u32(header.h),
        frame_count = u32(header.frames),
        tags = tags
    }
}

visualize_RGBA_img :: proc(img: []u8, img_w: int) {
    image_byte_size := len(img)

    for i := 3; i < image_byte_size; i += 4 {
        if img[i] <= 0 {
            fmt.print(".")
        }
        else {
            fmt.print("#")
        }
        if (i+1)%(img_w) == 0 {
            fmt.println()
        }
    }
}
