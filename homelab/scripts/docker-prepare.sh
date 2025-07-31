for dir in $(ls -d /home/*); do
    build_dir="$dir/build"
    docker_dir="$dir/docker"
    if [ -d "$docker_dir" ]; then
        echo "Preparing Docker scripts in $docker_dir for user $(basename $dir)"
        rm -rf $build_dir
        mkdir -p "$build_dir"
        for i in $(ls $docker_dir); do
            echo "Copying $i to $build_dir"
            cp "$docker_dir/$i" $build_dir --no-preserve=mode
        done

        chmod +x $build_dir/*
    fi
done
