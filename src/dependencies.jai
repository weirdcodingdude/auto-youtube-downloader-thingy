EXECUTABLE_TEMPLATE :: "%/%.exe";

dependencies_thread : Thread;
dependencies_path : string;

// this is a macro because I don't even want to call this function in debug builds
update_dependencies :: () #expand {
    #if IS_RELEASE_BUILD {
        if global_state.dependencies_check_stage == .NOT_CHECKED {
            global_state.dependencies_check_stage = .CHECKING;
            check_thirdparty_and_download_or_update_if_needed(THIRDPARTY_DIRECTORY, true);
        }
    }
}

check_thirdparty_and_download_or_update_if_needed :: (path : string, $in_parallel : bool) {
    ThirdpartyType :: enum {
        DENO;
        FFMPEG;
        YTDLP;
    }

    dependency_exists :: (type : ThirdpartyType, base_path : string) -> exists : bool, path_to_dependency_file : string {
        path_to_dependency_file : string;

        if #complete type == {
            case .DENO; {
                path_to_dependency_file = tprint(EXECUTABLE_TEMPLATE, base_path, "deno");
            }
            case .FFMPEG; {
                return file_exists(tprint(EXECUTABLE_TEMPLATE, base_path, "ffmpeg")) && file_exists(tprint(EXECUTABLE_TEMPLATE, base_path, "ffprobe")), "";
            }
            case .YTDLP; {
                path_to_dependency_file = tprint(EXECUTABLE_TEMPLATE, base_path, "yt-dlp");
            }
        }

        return file_exists(path_to_dependency_file), path_to_dependency_file;
    }

    install_thirdparty_if_does_not_exist :: (type : ThirdpartyType, base_path : string, garbage_path : string) -> installed : bool {
        log_missing :: (missing_path : string) {
            print("No %! Downloading latest version...\n", missing_path);
        }

        log_unpacking :: (unpacking_path : string) {
            print("Unpacking %...\n", unpacking_path);
        }

        log_moving :: (moving_file : string) {
            print("Moving file '%'...\n", moving_file);
        }

        download_from_github :: (url : string, to_directory : string) #expand {
            request_result, request_output, request_errors := run_command(
                "curl.exe",
                "--fail",
                "-L",
                "-o",
                to_directory,
                url
            );

            if request_result.type != .EXITED || request_result.exit_code != 0 {
                if #compile_time {
                    compiler_report(tprint("Unable to download '%' file to '%' directory!\n", url, to_directory));
                } else {
                    `return false;
                }
            }
        }

        unpack :: (zip_path : string, to_directory : string) #expand {
            request_result, request_output, request_errors := run_command(
                "tar",
                "-xf",
                zip_path,
                "-C",
                to_directory
            );

            if request_result.type != .EXITED || request_result.exit_code != 0 {
                if #compile_time {
                    compiler_report(tprint("Unable to unpack '%' into '%'!\n", zip_path, to_directory));
                } else {
                    `return false;
                }
            }
        }

        move :: (from : string, to : string) #expand {
            if !file_move(from, to) {
                if #compile_time {
                    compiler_report(tprint("Unable to move file from '%' to '%' directory", from, to));
                } else {
                    `return false;
                }
            }
        }


        if #complete type == {
            case .DENO; {
                exists, path := dependency_exists(type, base_path);
                if exists {
                    return false;
                }

                deno_zip_path := tprint("%/deno.zip", garbage_path);

                log_missing(path);
                download_from_github("https://github.com/denoland/deno/releases/latest/download/deno-x86_64-pc-windows-msvc.zip", deno_zip_path);

                log_unpacking(deno_zip_path);
                unpack(deno_zip_path, base_path);
            }
            case .FFMPEG; {
                ffmpeg_path  := tprint(EXECUTABLE_TEMPLATE, base_path, "ffmpeg");
                ffprobe_path := tprint(EXECUTABLE_TEMPLATE, base_path, "ffprobe");

                if file_exists(ffmpeg_path) && file_exists(ffprobe_path) {
                    return false;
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
                exists, path := dependency_exists(type, base_path);
                if exists {
                    return false;
                }

                log_missing(path);
                download_from_github("https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp.exe", path);
            }
        }

        print("Successfully installed dependency %\n", type);

        return true;
    }

    verify_installed_dependencies :: (path : string) -> bool {
        for enum_values_as_enum(ThirdpartyType) {
            if !dependency_exists(it, path) return false;
        }

        return true;
    }

    install_all :: (path : string) {
        garbage_path := tprint("%/garbage", path);

        if !make_directory_if_it_does_not_exist(path) {
            if #compile_time {
                compiler_report(tprint("Unable to make directory '%'", path));
            }
        }

        if !make_directory_if_it_does_not_exist(garbage_path) {
            if #compile_time {
                compiler_report(tprint("Unable to make directory '%'", garbage_path));
            }
        }

        #if in_parallel {
            global_state.dependency_info_message = "Installing deno dependency (0/4)";
        }
        install_thirdparty_if_does_not_exist(.DENO, path, garbage_path);

        #if in_parallel {
            global_state.dependency_info_message = "Installing yt-dlp dependency (1/4)";
        }
        // TODO: use installed on YTDLP
        install_thirdparty_if_does_not_exist(.YTDLP, path, garbage_path);

        #if in_parallel {
            global_state.dependency_info_message = "Installing ffmpeg dependency (2/4)";
        }
        install_thirdparty_if_does_not_exist(.FFMPEG, path, garbage_path);

        #if in_parallel {
            global_state.dependency_info_message = "Verifying installed dependencies (3/4)";
        }
        if !verify_installed_dependencies(path) {
            return;
        }

        #if in_parallel {
            global_state.dependency_info_message = "Deleting garbage (4/4)";
        }
        delete_directory(garbage_path);

        #if in_parallel {
            global_state.dependencies_check_stage = .CHECKED;
        }
    }

    #if in_parallel {
        worker_proc :: (used_thread : *Thread) -> s64 {
            install_all(dependencies_path);

            return 0;
        }


        dependencies_path = copy_string(path);

        if !thread_init(*dependencies_thread, worker_proc) {
            install_all(path);

            return;
        }

        thread_start(*dependencies_thread);
    } else {
        install_all(path);
    }
}