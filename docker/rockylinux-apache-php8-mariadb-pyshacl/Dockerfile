FROM rockylinux:10
ENV container=docker

LABEL maintainer="Karima Rafes <karima.rafes@gmail.com>"

LABEL description="Image docker for rockylinux with apache-php-mariadb-rdfunit"

#update the server
RUN dnf -y update; dnf clean all;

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
            -type l ! -name systemd-tmpfiles-setup.service \
            -exec rm -f {} + 2>/dev/null || true

VOLUME [ "/sys/fs/cgroup" ]

#HTTPD
RUN dnf -y install httpd; dnf clean all; systemctl enable httpd.service 
EXPOSE 80

#TOOLS
RUN dnf install --setopt=tsflags=nodocs -y wget git vim dnf-utils curl expect --nogpgcheck --allowerasing 

#Add Remi YUM repository
RUN  dnf config-manager --set-enabled crb -y \
    && dnf install https://dl.fedoraproject.org/pub/epel/epel-release-latest-10.noarch.rpm  -y \
    && dnf install https://rpms.remirepo.net/enterprise/remi-release-10.rpm  -y

#PHP8.5
RUN  dnf module install php:remi-8.5 -y \
    && dnf update php\* \
    && dnf install php php-opcache php-pecl-xdebug3 php-pdo php-pecl-imagick php-devel php-mbstring  php-mysql php-xml php-gd php-intl -y \
    && dnf clean all \
    && rm -rf /var/cache/dnf/*

#MARIADB
RUN wget https://downloads.mariadb.com/MariaDB/mariadb_repo_setup \
    && chmod +x mariadb_repo_setup \
    && ./mariadb_repo_setup --skip-maxscale \
    && dnf -y install MariaDB-server ; systemctl enable mariadb.service \
    && rm -f mariadb_repo_setup \
    && rm -rf /var/cache/dnf/* \
    && dnf clean all \
    && rm -rf /var/cache/dnf/*

EXPOSE	3306

# Mediawiki cache
RUN  mkdir -p /tmp/cache && chown -R apache:apache /tmp/cache

# #Tools for Mediawiki (node >v18)
RUN  curl -o- https://raw.githubusercontent.com/nvm-sh/nvm/v0.42.0/install.sh | bash \
    && source ~/.bashrc \
    && nvm --version \
    && nvm install --lts \
    && dnf install libatomic -y \
    && node --version \
    && npm --version \
    && n=$(which node);n=${n%/bin/node}; chmod -R 755 $n/bin/*; cp -r $n/{bin,lib,share} /usr/local \
    && dnf install gcc-c++ make -y \
    && curl -sL https://dl.yarnpkg.com/rpm/yarn.repo -o /etc/yum.repos.d/yarn.repo \
    && dnf install yarn composer -y \
    && dnf clean all \
    && rm -rf /var/cache/dnf/*
    
#Python : Pygments for SyntaxHighlight_GeSHi in Mediawiki and pyshacl for SHACL
RUN  dnf -y install python3 python3-pip \
    && pip install Pygments pyshacl rdflib \
    && dnf clean all \
    && rm -rf /var/cache/dnf/*
    	
# -----------------------------------------------------------------------------
# Custom XDebug configuration
# -----------------------------------------------------------------------------
#Disable by default XDEBUG3
RUN  { \
		echo 'xdebug.mode = off'; \
		echo ';xdebug.mode = debug'; \
		echo ';xdebug.mode = coverage'; \
		echo 'xdebug.client_host = 172.19.0.1'; \
		echo 'xdebug.client_port = 9000'; \
		echo 'xdebug.start_with_request=yes'; \
		echo ';TODO xdebug.log="/var/log/xdebug.log"' \
		echo 'xdebug.log_level=7'; \
	} >> /etc/php.d/xdebug.ini

# Prepare the configuration to check the coverage

RUN  mkdir -p /coverage/tools \
&& mkdir -p /coverage/log \
&& mkdir -p /coverage/report \
&& cp /etc/php.ini /etc/php_old.ini \
&& chown apache:apache /coverage -R \
&& sed -i 's/auto_prepend_file =/;auto_prepend_file = \/coverage\/tools\/coveragePrepend.php/' /etc/php.ini \
&& sed -i 's/auto_append_file =/;auto_append_file = \/coverage\/tools\/coverageAppend.php/' /etc/php.ini

EXPOSE	9000

CMD ["/usr/sbin/init"]

