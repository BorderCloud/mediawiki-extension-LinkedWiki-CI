### Build
```
docker build -f docker/rockylinux-virtuoso7/Dockerfile  -t rockylinux-virtuoso7 . 
```

### Build without cache
```
docker build  --rm --no-cache -f docker/rockylinux-virtuoso7/Dockerfile  -t rockylinux-virtuoso7 . 
```

### Run
```
docker run -tid \
--name  instance.rockylinux-virtuoso7 \
        --privileged \
        --cgroupns=host \
        -v /sys/fs/cgroup:/sys/fs/cgroup:rw \
        -h rockylinux-virtuoso7 \
        -d rockylinux-virtuoso7
```

### Stop the container
```
docker stop instance.rockylinux-virtuoso7
```

### Start the container
```
docker start instance.rockylinux-virtuoso7
```

### Delete the container
```
docker rm instance.rockylinux-virtuoso7
```

### Delete the image
```
docker images
docker rmi rockylinux-virtuoso7
```

### Open the shell
```
docker exec -it instance.rockylinux-virtuoso7 bash
```
