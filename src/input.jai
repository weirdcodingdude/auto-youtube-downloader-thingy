button_states : [128] ButtonState;

Button :: enum {
    ESCAPE;
    ENTER;
    ALT;
    CTRL;
    SHIFT;

    V;

    F4;

    LMB;
}

ButtonState :: struct {
    pressed : bool;
    in_state_for_seconds : float;
    repeat : bool;
}

handle_input :: () {
    for get_window_resizes() {
        refresh_window(it.window, it.width, it.height);
    }

    update_window_events();
    
    for events_this_frame {
        read_input_events(it);
    }

    global_state.mouse_screen_position = get_mouse_window_position();

    {
        if is_key_pressed(.ALT) && is_key_just_pressed(.F4) {
            quit_app();
        }

        if is_key_pressed(.CTRL) && is_key_just_pressed(.V) && !global_state.auto_mode_enabled {
            paste_link_into_input_field();
        }
    }
}

update_input_events :: () {
    for *button_states {
        it.in_state_for_seconds += global_state.dt;
        it.repeat = false;
    }
}

is_key_pressed :: inline (key : Button) -> bool {
    return button_states[cast(int) key].pressed;
}

is_key_just_pressed :: inline (key : Button, count_repeat_as_press := false) -> bool {
    return button_states[cast(int) key].pressed && button_states[cast(int) key].in_state_for_seconds == 0 || (count_repeat_as_press && button_states[cast(int) key].repeat);
}

key_in_state_for :: inline (key : Button) -> float {
    return button_states[cast(int) key].in_state_for_seconds;
}

#scope_file

read_input_events :: (event : Event) {
    update_button :: (button : Button, event : Event) {
        button_states[cast(int) button].pressed = xx event.key_pressed;
        button_states[cast(int) button].repeat = event.repeat;
        if !event.repeat {
            button_states[cast(int) button].in_state_for_seconds = 0;
        }
    }


    if event.type == .QUIT {
        quit_app();
    }

    if !event.key_code then return;

    if event.key_code == {
        case .MOUSE_BUTTON_LEFT; update_button(.LMB,    event);
        case .ESCAPE;            update_button(.ESCAPE, event);
        case .ENTER;             update_button(.ENTER,  event);
        case .ALT;               update_button(.ALT,    event);
        case .CTRL;              update_button(.CTRL,   event);
        case .SHIFT;             update_button(.SHIFT,   event);
        case .F4;                update_button(.F4,     event);

        case #char "V";          update_button(.V, event);
    }
}

get_mouse_window_position :: () -> Vector2 {
    x, y := get_mouse_pointer_position();
    y = window_height - y;
    Clamp(*x, 0, window_width);
    Clamp(*y, 0, window_height);

    return .{xx x, xx y};
}