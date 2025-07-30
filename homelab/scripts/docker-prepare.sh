wd=/home/$(whoami)
build_dir="$wd/build"
docker_dir="$wd/docker"

rm -rf $build_dir
mkdir -p "$build_dir"
for i in $(ls $docker_dir); do
    cp "$docker_dir/$i" $build_dir --no-preserve=mode
done

chmod +x $build_dir/*
