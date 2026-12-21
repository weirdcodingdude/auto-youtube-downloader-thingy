// TODO: move makedir's with logging to a function

#scope_file

EXECUTABLE_NAME :: "Auto youtube downloader thingy";
YTDLP_CONFIG_NAME :: "yt-dlp.conf";
FONT_NAME :: "Molot.otf";

#run {
    #import "Basic";
    #import "Compiler";
    #import "File";
    #import "File_Utilities";
    #import "Process";
    #import "String";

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
    if !make_directory_if_it_does_not_exist(thirdparty_path) {
        compiler_report(tprint("Unable to make directory '%'", thirdparty_path));
    }

    if !copy_file(tprint("%/%", build_asset_path, YTDLP_CONFIG_NAME), tprint("%/%", asset_path, YTDLP_CONFIG_NAME)) {
        compiler_report(tprint("Unable to copy ytdlp config to '%' directory", asset_path));
    }
    if !copy_file(tprint("%/%", build_asset_path, FONT_NAME), tprint("%/%", asset_path, FONT_NAME)) {
        compiler_report(tprint("Unable to copy font file to '%' directory", asset_path));
    }

    if !file_move(tprint("src/.build/%.exe", EXECUTABLE_NAME), tprint("%/%.exe", target_directory, EXECUTABLE_NAME)) {
        compiler_report(tprint("Unable to move built .exe file to '%' directory", target_directory));
    }
    
    check_thirdparty_and_download_if_needed(build_thirdparty_path);

    if !copy_directory(build_thirdparty_path, thirdparty_path) {
        compiler_report(tprint("Unable to move thirdparty files to '%' directory", target_directory));
    }

    if !is_release_build {
        print("\n============\n");
        print("Running app");
        print("\n============\n\n");

        run_command(tprint("%/%.exe", target_directory, EXECUTABLE_NAME));
    }
}

check_thirdparty_and_download_if_needed :: (path : string) {
    ThirdpartyType :: enum {
        DENO;
        FFMPEG;
        YTDLP;
    }

    install_thirdparty_if_does_not_exist :: (type : ThirdpartyType, base_path : string, garbage_path : string) {
        EXECUTABLE_TEMPLATE :: "%/%.exe";

        log_missing :: (missing_path : string) {
            print("No %! Downloading latest version...\n", missing_path);
        }

        log_unpacking :: (unpacking_path : string) {
            print("Unpacking %...\n", unpacking_path);
        }

        log_moving :: (moving_file : string) {
            print("Moving file '%'...\n", moving_file);
        }

        download_from_github :: (url : string, to_directory : string) {
            request_result, request_output, request_errors := run_command(
                "curl.exe",
                "-L",
                "-o",
                to_directory,
                url
            );

            if request_result.type != .EXITED || request_result.exit_code != 0 {
                compiler_report(tprint("Unable to download '%' file to '%' directory!\n", url, to_directory));
            }
        }

        unpack :: (zip_path : string, to_directory : string) {
            request_result, request_output, request_errors := run_command(
                "tar",
                "-xf",
                zip_path,
                "-C",
                to_directory
            );

            if request_result.type != .EXITED || request_result.exit_code != 0 {
                compiler_report(tprint("Unable to unpack '%' into '%'!\n", zip_path, to_directory));
            }
        }

        move :: (from : string, to : string) {
            if !file_move(from, to) {
                compiler_report(tprint("Unable to move file from '%' to '%' directory", from, to));
            }
        }


        if #complete type == {
            case .DENO; {
                deno_path := tprint(EXECUTABLE_TEMPLATE, base_path, "deno");

                if file_exists(deno_path) {
                    return;
                }

                deno_zip_path := tprint("%/deno.zip", garbage_path);

                log_missing(deno_path);
                download_from_github("https://github.com/denoland/deno/releases/latest/download/deno-x86_64-pc-windows-msvc.zip", deno_zip_path);

                log_unpacking(deno_zip_path);
                unpack(deno_zip_path, base_path);
            }
            case .FFMPEG; {
                ffmpeg_path  := tprint(EXECUTABLE_TEMPLATE, base_path, "ffmpeg");
                ffprobe_path := tprint(EXECUTABLE_TEMPLATE, base_path, "ffprobe");

                if file_exists(ffmpeg_path) && file_exists(ffprobe_path) {
                    return;
                }

                delete_directory(ffmpeg_path);
                delete_directory(ffprobe_path);

                ffmpeg_zip_path := tprint("%/ffmpeg.zip", garbage_path);

                log_missing(ffmpeg_path);
                download_from_github("https://github.com/yt-dlp/FFmpeg-Builds/releases/latest/download/ffmpeg-master-latest-win64-gpl.zip", ffmpeg_zip_path);

                log_unpacking(ffmpeg_zip_path);
                unpack(ffmpeg_zip_path, garbage_path);

                log_moving(ffmpeg_path);
                move(tprint(tprint("%/ffmpeg-master-latest-win64-gpl/bin/ffmpeg.exe", garbage_path)), ffmpeg_path);

                log_moving(ffprobe_path);
                move(tprint(tprint("%/ffmpeg-master-latest-win64-gpl/bin/ffprobe.exe", garbage_path)), ffprobe_path);
            }
            case .YTDLP; {
                ytdlp_path := tprint(EXECUTABLE_TEMPLATE, base_path, "yt-dlp");

                if file_exists(ytdlp_path) {
                    return;
                }

                log_missing(ytdlp_path);
                download_from_github("https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp.exe", ytdlp_path);
            }
        }

        print("Successfully installed dependency %\n", type);
    }

    garbage_path := tprint("%/garbage", path);

    if !make_directory_if_it_does_not_exist(path) {
        compiler_report(tprint("Unable to make directory '%'", path));
    }
    if !make_directory_if_it_does_not_exist(garbage_path) {
        compiler_report(tprint("Unable to make directory '%'", garbage_path));
    }

    install_thirdparty_if_does_not_exist(.DENO, path, garbage_path);
    install_thirdparty_if_does_not_exist(.YTDLP, path, garbage_path);
    install_thirdparty_if_does_not_exist(.FFMPEG, path, garbage_path);

    print("Deleting garbage...\n");
    delete_directory(garbage_path);
}