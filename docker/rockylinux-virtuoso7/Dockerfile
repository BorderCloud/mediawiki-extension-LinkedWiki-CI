FROM rockylinux:10
ENV container=docker

LABEL maintainer="Karima Rafes <karima.rafes@gmail.com>"

LABEL description="Image docker for rockylinux with Virtuoso7"

#update the server
RUN dnf -y update; dnf clean all;

STOPSIGNAL SIGRTMIN+3

RUN dnf -y install systemd \
    && dnf clean all \
    && rm -rf /var/cache/dnf/* \
    && find /lib/systemd/system/sysinit.target.wants/ \
            /lib/systemd/system/multi-user.target.wants/ \
            /lib/systemd/system/local-fs.target.wants/ \
            /lib/systemd/system/sockets.target.wants/*udev* \
            /lib/systemd/system/sockets.target.wants/*initctl* \
            /lib/systemd/system/basic.target.wants/ \
            /lib/systemd/system/anaconda.target.wants/ \
            /etc/systemd/system/*.wants/* \
            -type l -exec rm -f {} + 2>/dev/null || true

VOLUME [ "/sys/fs/cgroup" ]

RUN dnf -y install epel-release dnf-plugins-core \
    && dnf config-manager --set-enabled crb \
    && dnf -y install \
        langpacks-en langpacks-fr glibc-all-langpacks \
        "@Development Tools" \
		gcc  autoconf automake libtool flex bison gperf gawk m4 make \
		openssl openssl-devel readline-devel wget \
        libxml2-devel libuuid-devel uuid-devel \
        ImageMagick ImageMagick-devel openldap-devel \
        net-tools git mailx iproute which \
    && dnf clean all \
    && rm -rf /var/cache/dnf/*

# #build virtuoso
RUN  git clone --depth 1 -b stable/7 https://github.com/openlink/virtuoso-opensource.git \
    && cd virtuoso-opensource \
    && export CFLAGS="-O2 -m64" \
    && ./autogen.sh \
    && ./configure --enable-maintainer-mode --prefix=/usr/local/virtuoso \
            --enable-ods-vad \
            --with-readline \
            && make \
            && make install


RUN  ln -s /usr/local/virtuoso/bin/virtuoso-t /usr/bin/virtuoso-t  2>&1 || true \
&& ln -s /usr/local/virtuoso/bin/isql /usr/bin/isql  2>&1 || true \
&& mkdir /data \
&& cp /usr/local/virtuoso/var/lib/virtuoso/db/virtuoso.ini /data/virtuoso.ini \
&& sed -i 's/\/usr\/local\/virtuoso\/var\/lib\/virtuoso\/db/\/data/' /data/virtuoso.ini

RUN { \
		echo '#!/bin/sh'; \
		echo '# description: Script to start the server Virtuoso'; \
		echo ''; \
		echo 'DBAPASSWORD="dba"'; \
		echo 'CONFIGFILE="/data/virtuoso.ini"'; \
		echo '#INITBD="/data/init.sql"'; \
		echo ''; \
		echo 'virtuoso-t -c $CONFIGFILE +wait'; \
		echo '#isql 1111 dba $DBAPASSWORD $INITBD'; \
	} >> /data/start.sh

RUN { \
		echo '#!/bin/sh'; \
		echo '# description: Script to stop the server Virtuoso'; \
		echo ' '; \
		echo 'DBAPASSWORD="dba"'; \
		echo ' '; \
		echo 'isql 1111 dba $DBAPASSWORD -K'; \
		echo 'sleep 5'; \
		} >> /data/stop.sh

RUN { \
		echo ''; \
		echo '[Unit]'; \
		echo 'Description=Virtuoso Open-Source server daemon'; \
		echo 'After=network.target'; \
		echo ''; \
		echo '[Service]'; \
		echo 'Type=simple'; \
		echo 'Restart=always'; \
		echo 'RestartSec=5'; \
		echo 'ExecStart=/usr/bin/virtuoso-t -f -c /data/virtuoso.ini +wait'; \
		echo 'ExecReload=/data/stop.sh'; \
		echo 'ExecStop=/data/stop.sh'; \
		echo 'PrivateTmp=true'; \
		echo ''; \
		echo '[Install]'; \
		echo 'WantedBy=multi-user.target'; \
	} >> /etc/systemd/system/virtuoso.service
	
	

RUN chmod +x /data/start.sh \
	&& chmod +x /data/stop.sh \
	&& systemctl enable virtuoso
	
# Enable CORS
COPY docker/rockylinux-virtuoso7/enable_CORS_all_domains.sql /tmp/enable_CORS_all_domains.sql
RUN virtuoso-t -c /data/virtuoso.ini +wait \
 	&& isql 1111 dba dba /tmp/enable_CORS_all_domains.sql \
 	&& isql 1111 dba dba -K \
 	&& sleep 5

# --build-arg initfile=grantAll.sql
# --build-arg initfile=grantPrivate.sql
# --build-arg initfile=grantPublic.sql
# ARG initfile=grantAll.sql
# COPY $initfile /data/virtuoso_init.sql
# RUN virtuoso-t -c /data/virtuoso.ini +wait \
# 	&& isql 1111 dba dba /data/virtuoso_init.sql \
# 	&& isql 1111 dba dba -K \
# 	&& sleep 5

EXPOSE 8890

RUN { \
		echo '[varnish]'; \
		echo 'name=varnish'; \
		echo 'baseurl=https://packages.varnish-software.com/varnish/el/$releasever/$basearch'; \
		echo 'repo_gpgcheck=1'; \
		echo 'enabled=1'; \
		echo 'gpgcheck=0'; \
		echo 'gpgkey=https://packages.varnish-software.com/varnish/varnish.pub.asc'; \
		echo 'sslverify=1'; \
		echo 'sslcacert=/etc/pki/tls/certs/ca-bundle.crt'; \
	} >> /etc/yum.repos.d/varnish.repo

RUN dnf install -y  varnish epel-release varnish-modules 
    
COPY docker/rockylinux-virtuoso7/varnish.service /etc/systemd/system
COPY docker/rockylinux-virtuoso7/default.vcl /etc/varnish/default.vcl
# COPY docker/rockylinux-virtuoso7/rewriting.vtc /etc/varnish/rewriting.vtc

RUN systemctl enable varnish

RUN virtuoso-t -h || (exit 0)

EXPOSE 80
            
CMD ["/usr/sbin/init"]
