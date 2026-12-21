MAX_DELTA_TIME :: 0.2;
FONT_SIZE :: 24;

INPUT_FIELD_HEIGHT :: 50;
INPUT_FIELD_PADDING :: 5;
INPUT_FIELD_COLOR :: Vector4.{0.1, 0.1, 0.1, 1};

window : Window_Type;
window_width, window_height := 800, 600;
window_name := "Auto youtube downloader thingy";

font : *Simp.Dynamic_Font;

TextInfo :: struct {
    contents : string;
    x, y : int;
    color : Vector4;
}

init_rendering :: () {
    #if OS == .WINDOWS {
        #import "Windows";

        SetProcessDPIAware();
        timeBeginPeriod(1);
    }

    window = create_window(window_width, window_height, window_name);
    Simp.set_render_target(window);

    init_font();
}

render :: () {
    Simp.clear_render_target(0, 0, 0, 0);

    draw_link_input_field();
}

refresh_window :: (window_to_refresh : Window_Type, new_width : int, new_height : int) {
    window_width = new_width;
    window_height = new_height;

    Simp.update_window(window_to_refresh);
}

#scope_file

init_font :: () {
    font = Simp.get_font_at_size(ASSET_DIRECTORY, "Molot.otf", FONT_SIZE);

    assert(font != null);
}

draw_text :: (using text_info : TextInfo) {
    if !contents {
        return;
    }

    Simp.draw_text(font, x, y, contents, color);
}

draw_link_input_field :: () {
    actual_font_size := get_actual_font_size(font);

    y := window_height - INPUT_FIELD_PADDING - actual_font_size;

    input_field_header : TextInfo;
    input_field_header.contents = "Enter link";
    input_field_header.color = .{1, 1, 1, 1};
    text_width := get_text_width(input_field_header.contents);
    input_field_header.x = (window_width - text_width) / 2;
    input_field_header.y = y;
    draw_text(input_field_header);

    y -= INPUT_FIELD_PADDING;

    x0 := cast(float) (INPUT_FIELD_PADDING);
    y0 := cast(float) (y - INPUT_FIELD_HEIGHT);
    x1 := cast(float) (window_width - INPUT_FIELD_PADDING);
    y1 := cast(float) y;
    Simp.immediate_quad(x0, y0, x1, y1, INPUT_FIELD_COLOR);

    if global_state.active_link_text {
        link_text : TextInfo;
        link_text.contents = global_state.active_link_text;
        link_text.color = .{0.9, 0.9, 0.9, 1};
        text_width = get_text_width(link_text.contents);
        link_text.x = (window_width - text_width) / 2;
        link_text.y = y - actual_font_size - (INPUT_FIELD_HEIGHT - actual_font_size) / 2;
        draw_text(link_text);
    
        y -= INPUT_FIELD_HEIGHT + INPUT_FIELD_PADDING;

        // Download button
        {
            download_button_color := ifx global_state.is_hovering_download_button then Vector4.{0.3, 0.8, 0.3, 1} else Vector4.{0.3, 0.5, 0.3, 1};


            x0, y0, x1, y1 = get_download_button_rect();
            Simp.immediate_quad(x0, y0, x1, y1, download_button_color);

            link_text : TextInfo;
            link_text.contents = "Download";
            link_text.color = .{1, 1, 1, 1};
            text_width = get_text_width("Download");
            link_text.x = (window_width - text_width) / 2;
            link_text.y = y - actual_font_size - (INPUT_FIELD_HEIGHT - actual_font_size) / 2;
            draw_text(link_text);
        }
    }
}

get_text_width :: inline (text : string) -> s64 {
    return Simp.prepare_text(font, text);
}