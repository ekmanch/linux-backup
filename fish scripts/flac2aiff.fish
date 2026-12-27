#!/usr/bin/env fish
#
# flac2aiff.fish — batch convert .flac files to .aiff (bit-perfect, no re-encoding of audio)
#
# Usage:
#   ./flac2aiff.fish /path/to/flac-folder /path/to/output-folder
#   ./flac2aiff.fish /path/to/some-album.zip /path/to/output-folder
#
# Notes:
#   - Source can be a folder of .flac files OR a .zip archive containing them
#     (the zip is extracted to a temp dir first, then cleaned up afterward).
#   - Recurses into subfolders and mirrors the folder structure in the output.
#   - Skips a file if the matching .aiff already exists in the output folder
#     (so you can re-run safely after adding new FLACs).
#   - Preserves bit depth automatically (16-bit -> pcm_s16le, 24-bit -> pcm_s24le, etc).
#   - Copies over common tags (artist, title, album...) where AIFF supports them.

function main
    if test (count $argv) -ne 2
        echo "Usage: flac2aiff.fish <flac_folder_or_zip> <destination_folder>"
        return 1
    end

    set src_arg $argv[1]
    set dst $argv[2]
    set tmp_extract ""

    if test -f "$src_arg"
        # Only accept a plain file if it's a .zip
        if not string match -qi '*.zip' -- "$src_arg"
            echo "Error: '$src_arg' is a file but not a .zip archive."
            return 1
        end

        if not command -q unzip
            echo "Error: unzip is not installed. Install it first, e.g.:"
            echo "  sudo pacman -S unzip"
            return 1
        end

        # Create the temp extraction dir inside the output folder (not system /tmp)
        # so any leftover mess from a crash/interrupt is easy to spot and clean up.
        mkdir -p "$dst"
        set tmp_extract (mktemp -d "$dst/_flac2aiff_extract.XXXXXX")
        echo "Extracting zip to temp folder: $tmp_extract"
        if not unzip -q "$src_arg" -d "$tmp_extract"
            echo "Error: failed to extract '$src_arg'."
            rm -rf "$tmp_extract"
            return 1
        end

        set src "$tmp_extract"
    else if test -d "$src_arg"
        set src "$src_arg"
    else
        echo "Error: source '$src_arg' does not exist (expected a folder or a .zip file)."
        return 1
    end

    if not command -q ffmpeg
        echo "Error: ffmpeg is not installed. Install it first, e.g.:"
        echo "  sudo pacman -S ffmpeg"
        if test -n "$tmp_extract"
            rm -rf "$tmp_extract"
        end
        return 1
    end

    mkdir -p "$dst"

    set count 0
    set skipped 0
    set failed 0

    for flac_file in (find "$src" -type f -iname "*.flac")
        set rel_path (string replace "$src/" "" "$flac_file")
        set rel_dir (dirname "$rel_path")
        set filename (basename "$rel_path" .flac)

        set out_dir "$dst/$rel_dir"
        set out_file "$out_dir/$filename.aiff"

        mkdir -p "$out_dir"

        if test -f "$out_file"
            echo "Skip (exists): $rel_path"
            set skipped (math $skipped + 1)
            continue
        end

        # Detect source bit depth so we match it exactly (no upsampling/downsampling).
        # bits_per_sample is the reliable field; bits_per_raw_sample is often "0"/unset.
        set bits (ffprobe -v error -select_streams a:0 \
            -show_entries stream=bits_per_sample \
            -of default=noprint_wrappers=1:nokey=1 "$flac_file")

        if test -z "$bits" -o "$bits" = "0"
            set bits (ffprobe -v error -select_streams a:0 \
                -show_entries stream=bits_per_raw_sample \
                -of default=noprint_wrappers=1:nokey=1 "$flac_file")
        end

        # AIFF is big-endian PCM (the Mac/pre-Intel equivalent of WAV) — it will
        # reject little-endian codecs like pcm_s24le with "incorrect codec parameters".
        switch $bits
            case 16
                set codec pcm_s16be
            case 24
                set codec pcm_s24be
            case 32
                set codec pcm_s32be
            case '*'
                set codec pcm_s24be  # sensible fallback if detection fails
        end

        echo "Converting: $rel_path  ($bits-bit -> $codec)"

        # -map 0:a:0 -vn: only take the audio stream, drop any embedded cover art
        # (AIFF can't hold an image/video stream and will fail to write otherwise)
        if ffmpeg -y -loglevel error -i "$flac_file" \
            -map 0:a:0 -vn -map_metadata 0 -c:a "$codec" "$out_file"
            set count (math $count + 1)
        else
            echo "  FAILED: $rel_path"
            set failed (math $failed + 1)
        end
    end

    if test -n "$tmp_extract"
        rm -rf "$tmp_extract"
    end

    echo ""
    echo "Done. Converted: $count, Skipped: $skipped, Failed: $failed"
    echo "Output folder: $dst"
end

main $argv
