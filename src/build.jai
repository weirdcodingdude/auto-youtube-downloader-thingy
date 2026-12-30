// TODO: move makedir's with logging to a function

#scope_file

EXECUTABLE_NAME :: "Auto youtube downloader thingy";
YTDLP_CONFIG_NAME :: "yt-dlp.conf";
FONT_NAME :: "Molot.otf";
PLAYLIST_CONFIG_NAME :: "playlist.txt";

#run {
    #import "Basic";
    #import "Compiler";
    #import "File";
    #import "File_Utilities";
    #import "Process";
    #import "String";
    #import "Thread";

    #load "dependencies.jai";

    build_succeeded := true;

    args := get_toplevel_command_line();
    is_release_build := array_find(args, "-release");

    set_build_options_dc(.{do_output = false, write_added_strings = false});

    w := compiler_create_workspace("App Workspace");
    if !w {
        return;
    }

    options := get_build_options(w);
    options.output_executable_name = EXECUTABLE_NAME;
    options.output_path = ".build/";
    // ON/OFF verbose output
    // options.text_output_flags = xx 0;

    linker_arguments : [..]string;

    if is_release_build {
        set_optimization(*options, .VERY_OPTIMIZED, preserve_debug_info = false);

        array_add(*linker_arguments, "/NOIMPLIB");
        array_add(*linker_arguments, "/NOEXP");
    } else {
        set_optimization(*options, .DEBUG);

        options.backend = .X64;
        options.enable_bytecode_inliner = false;
    }

    options.additional_linker_arguments = linker_arguments;
    set_build_options(options, w);

    compiler_begin_intercept(w);

    add_build_file("first.jai", w);
    add_build_string(tprint("IS_RELEASE_BUILD :: %;\n", is_release_build), w);

    while true {
        message := compiler_wait_for_message();
        if !message break;

        if message.workspace != w {
            if message.kind == .COMPLETE {
                break;
            }

            continue;
        }

        if message.kind == .COMPLETE {
            build_succeeded = (cast(*Message_Complete) message).error_code == .NONE;

            break;
        }
    }

    compiler_end_intercept(w);

    if build_succeeded {
        print("App compiled. Running post-build steps...\n");
        run_post_build_steps(is_release_build);
    }
}

run_post_build_steps :: (is_release_build : bool) #expand {
    {
        file_working_directory := get_working_directory();
        current_working_directory := slice(file_working_directory, 0, find_index_from_right(file_working_directory, "\\"));

        set_working_directory(current_working_directory);
    }

    target_directory : string;
    build_asset_path := "src/asset";
    build_thirdparty_path := "thirdparty";

    // setting icon
    if is_release_build {
        #import "Windows_Resources";
        #import "Ico_File";

        exe_name := tprint("src/.build/%.exe", EXECUTABLE_NAME);
        // TODO: currently create_ico_file_from_bitmap_filename creates higher-resolution icons that are linearly interpolated.
        // It seems reasonable to tweak it to use stbir_resize_uint8_generic instead of stbir_resize_uint8_srgb in do_icon_entry with disabled interpolation
        if !set_icon_by_data(exe_name, create_ico_file_from_bitmap_filename(tprint("%/executable_icon.png", build_asset_path))) {
            compiler_report("Unable to set icon to an executable");
        }

        manifest_options : Manifest_Options;
        add_manifest_to_executable(exe_name, manifest_options);

        target_directory = EXECUTABLE_NAME;
    } else {
        target_directory = "debug";
    }

    asset_path := tprint("%/asset", target_directory);
    thirdparty_path := tprint("%/thirdparty", target_directory);

    if file_exists(target_directory) && !delete_directory(target_directory) {
        compiler_report(tprint("Unable to delete existing '%' directory", target_directory));
    }

    if !make_directory_if_it_does_not_exist(target_directory) {
        compiler_report(tprint("Unable to make directory '%'", target_directory));
    }
    if !make_directory_if_it_does_not_exist(asset_path) {
        compiler_report(tprint("Unable to make directory '%'", asset_path));
    }
    if !copy_file(tprint("%/%", build_asset_path, YTDLP_CONFIG_NAME), tprint("%/%", asset_path, YTDLP_CONFIG_NAME)) {
        compiler_report(tprint("Unable to copy ytdlp config to '%' directory", asset_path));
    }
    if !copy_file(tprint("%/%", build_asset_path, FONT_NAME), tprint("%/%", asset_path, FONT_NAME)) {
        compiler_report(tprint("Unable to copy font file to '%' directory", asset_path));
    }
    if file_exists(tprint("%/%", build_asset_path, PLAYLIST_CONFIG_NAME)) && !copy_file(tprint("%/%", build_asset_path, PLAYLIST_CONFIG_NAME), tprint("%/%", asset_path, PLAYLIST_CONFIG_NAME)) {
        compiler_report(tprint("Unable to copy playlist config to '%' directory", asset_path));
    }

    if !file_move(tprint("src/.build/%.exe", EXECUTABLE_NAME), tprint("%/%.exe", target_directory, EXECUTABLE_NAME)) {
        compiler_report(tprint("Unable to move built .exe file to '%' directory", target_directory));
    }
    
    if !is_release_build {
        if !make_directory_if_it_does_not_exist(thirdparty_path) {
            compiler_report(tprint("Unable to make directory '%'", thirdparty_path));
        }

        check_thirdparty_and_download_or_update_if_needed(build_thirdparty_path, false);

        if !copy_directory(build_thirdparty_path, thirdparty_path) {
            compiler_report(tprint("Unable to move thirdparty files to '%' directory", target_directory));
        }
    }

    if !is_release_build {
        print("\n============\n");
        print("Running app");
        print("\n============\n\n");

        run_command(tprint("%/%.exe", target_directory, EXECUTABLE_NAME));
    }
}