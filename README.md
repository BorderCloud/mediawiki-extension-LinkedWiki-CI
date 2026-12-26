[![Tests with MediaWiki 1.47](https://github.com/BorderCloud/mediawiki-extension-LinkedWiki-CI/actions/workflows/Test-with-MediaWiki-1.47.yml/badge.svg)](https://github.com/BorderCloud/mediawiki-extension-LinkedWiki-CI/actions/workflows/Test-with-MediaWiki-1.47.yml)


## mediawiki-extensions-LinkedWiki-CI

GitHub Actions for MediaWiki's [LinkedWiki extension](https://www.mediawiki.org/wiki/Extension:LinkedWiki) and its dependencies.

### How to test the LinkedWiki extension

1. Clone this project.

2. Prepare two folders with MediaWiki (for example, with `REL1_47` as shown below):
```bash
chmod +x deployMediawiki.sh
chmod +x deploy2Mediawiki.sh
./deployMediawiki.sh REL1_47 servers/mediawiki1/htdocs
cp -R servers/mediawiki1/htdocs servers/mediawiki2/htdocs
./deploy2Mediawiki.sh REL1_47 servers/mediawiki1/htdocs
./deploy2Mediawiki.sh REL1_47 servers/mediawiki2/htdocs
```

3. Start two instances of MediaWiki (one private and one public) and two RDF databases with SPARQL services:
```bash
docker compose -f docker-compose_php8.yml up -d

```

4. Install instances of MediaWiki:
```bash
cat ./mariadb_secure.sh | docker exec -i instance1.rockylinux-apache-php-mariadb-pyshacl bash
cat ./mariadb_secure.sh | docker exec -i instance2.rockylinux-apache-php-mariadb-pyshacl bash

# Move old LocalSettings
mv ./servers/mediawiki1/htdocs/w/LocalSettings.php ./servers/mediawiki1/htdocs/w/LocalSettings_old.php
mv ./servers/mediawiki2/htdocs/w/LocalSettings.php ./servers/mediawiki2/htdocs/w/LocalSettings_old.php

echo 'php /var/www/mediawiki/htdocs/w/maintenance/install.php --dbname=wikidb --dbserver="localhost" --installdbuser=root --installdbpass=dockerpass --dbuser=root --dbpass=dockerpass --server="http://serverdev-mediawiki1.localdomain" --scriptpath=/w --lang=en --pass=dockerpass --skins=Vector --confpath="/tmp" "Wiki" "Admin"' | docker exec -i instance1.rockylinux-apache-php-mariadb-pyshacl bash
echo 'php /var/www/mediawiki/htdocs/w/maintenance/install.php --dbname=wikidb --dbserver="localhost" --installdbuser=root --installdbpass=dockerpass --dbuser=root --dbpass=dockerpass --server="http://serverdev-mediawiki2.localdomain" --scriptpath=/w --lang=en --pass=dockerpass --skins=Vector --confpath="/tmp" "Wiki" "Admin"' | docker exec -i instance2.rockylinux-apache-php-mariadb-pyshacl bash

echo 'cat /tmp/LocalSettings.php' | docker exec -i instance1.rockylinux-apache-php-mariadb-pyshacl bash > ./servers/mediawiki1/htdocs/w/LocalSettings_generate.php
sed -i 's/wgDefaultSkin = "vector-2022"/wgDefaultSkin = "vector"/g' ./servers/mediawiki1/htdocs/w/LocalSettings_generate.php
sed -i 's/\$wgCacheDirectory = "\$IP\/cache";/\$wgCacheDirectory = "\/tmp\/cache";/g' ./servers/mediawiki1/htdocs/w/LocalSettings_generate.php
cat ./servers/mediawiki1/htdocs/w/LocalSettings_generate.php >> ./servers/mediawiki1/htdocs/w/LocalSettings.php
cat ./config/wiki.php >> ./servers/mediawiki1/htdocs/w/LocalSettings.php
cat ./config/wiki_private.php >> ./servers/mediawiki1/htdocs/w/LocalSettings.php
cat ./config/extensions.php >> ./servers/mediawiki1/htdocs/w/LocalSettings.php
cat ./config/linkedwiki_mediawiki1.php >> ./servers/mediawiki1/htdocs/w/LocalSettings.php

echo 'cat /tmp/LocalSettings.php' | docker exec -i instance2.rockylinux-apache-php-mariadb-pyshacl bash > ./servers/mediawiki2/htdocs/w/LocalSettings_generate.php
sed -i 's/wgDefaultSkin = "vector-2022"/wgDefaultSkin = "vector"/g' ./servers/mediawiki2/htdocs/w/LocalSettings_generate.php
sed -i 's/\$wgCacheDirectory = "\$IP\/cache";/\$wgCacheDirectory = "\/tmp\/cache";/g' ./servers/mediawiki2/htdocs/w/LocalSettings_generate.php
cat ./servers/mediawiki2/htdocs/w/LocalSettings_generate.php >> ./servers/mediawiki2/htdocs/w/LocalSettings.php
cat ./config/wiki.php >> ./servers/mediawiki2/htdocs/w/LocalSettings.php
cat ./config/wiki_public.php >> ./servers/mediawiki2/htdocs/w/LocalSettings.php
cat ./config/extensions.php >> ./servers/mediawiki2/htdocs/w/LocalSettings.php
cat ./config/linkedwiki_mediawiki2.php >> ./servers/mediawiki2/htdocs/w/LocalSettings.php

echo "Create folder images"
echo 'cp /var/www/mediawiki/htdocs/w/images /var/www/mediawiki-images -R -p ; mkdir -p /var/www/mediawiki-images/deleted ; chown apache:apache /var/www/mediawiki-images -R' | docker exec -i instance1.rockylinux-apache-php-mariadb-pyshacl bash
echo 'cp /var/www/mediawiki/htdocs/w/images /var/www/mediawiki-images -R -p ; mkdir -p /var/www/mediawiki-images/deleted ; chown apache:apache /var/www/mediawiki-images -R' | docker exec -i instance2.rockylinux-apache-php-mariadb-pyshacl bash

echo 'php /var/www/mediawiki/htdocs/w/maintenance/update.php --quick' | docker exec -i instance1.rockylinux-apache-php-mariadb-pyshacl bash
echo 'php /var/www/mediawiki/htdocs/w/maintenance/update.php --quick' | docker exec -i instance2.rockylinux-apache-php-mariadb-pyshacl bash

cat ./config/sparql_grantPrivate.sql | docker exec -i instance1.rockylinux-virtuoso7 isql 1111 dba dba
cat ./config/sparql_grantPublic.sql | docker exec -i instance2.rockylinux-virtuoso7 isql 1111 dba dba
```

5. Enable coverage mode in XDebug:
```bash
echo 'sed -i "s/;auto_prepend_file =/auto_prepend_file =/" /etc/php.ini && sed -i "s/;auto_append_file =/auto_append_file =/" /etc/php.ini && sed -i "s/xdebug.mode = off/xdebug.mode = coverage/" /etc/php.d/xdebug.ini && systemctl restart php-fpm && chown apache:apache /coverage/log -R && chmod -R o+r /coverage/log' | docker exec -i instance1.rockylinux-apache-php-mariadb-pyshacl bash
echo 'sed -i "s/;auto_prepend_file =/auto_prepend_file =/" /etc/php.ini && sed -i "s/;auto_append_file =/auto_append_file =/" /etc/php.ini && sed -i "s/xdebug.mode = off/xdebug.mode = coverage/" /etc/php.d/xdebug.ini && systemctl restart php-fpm && chown apache:apache /coverage/log -R && chmod -R o+r /coverage/log' | docker exec -i instance2.rockylinux-apache-php-mariadb-pyshacl bash
```

6. Install WDIO:
```bash
cd ./test/wdio
yarn install
```

7. Clean logs and reports:
```bash
chmod +x ./coverage/tools/cleanReport.sh
mkdir -p ./coverage/log
mkdir -p ./coverage/report
echo '/coverage/tools/cleanReport.sh' | docker exec -i instance1.rockylinux-apache-php-mariadb-pyshacl bash
echo '/coverage/tools/cleanReport.sh' | docker exec -i instance2.rockylinux-apache-php-mariadb-pyshacl bash
rm -rf ./coverage/log/*
rm -rf ./coverage/report/*
```

8. Check Selenium and MediaWiki:
```bash
cd ./test/wdio
# DEBUG=true npx wdio wdio.check_selenium.js
_BROWSER=chrome npx wdio wdio.check_selenium.js
```

9. Initialize wiki users and a bot:
```bash
# DEBUG=true npx wdio wdio.create_users.js
_BROWSER=chrome npx wdio run wdio.create_users.js
echo 'php /var/www/mediawiki/htdocs/w/maintenance/createBotPassword.php --grants basic,createeditmovepage,editdata,delete,editpage,uploadeditmovefile,uploadfile,highvolume --appid mediawiki1 UserData ff38s9u4feh07vjs2s6t88dh2pv5cfgv' | docker exec -i instance2.rockylinux-apache-php-mariadb-pyshacl bash
```

10. Clean logs before new tests:
```bash
echo '/coverage/tools/cleanReport.sh' | docker exec -i instance1.rockylinux-apache-php-mariadb-pyshacl bash
echo '/coverage/tools/cleanReport.sh' | docker exec -i instance2.rockylinux-apache-php-mariadb-pyshacl bash
rm -rf ./coverage/log/*
```

11. Execute the test suite of the `NamespaceData` extension:
```bash
cd ./test/wdio
# DEBUG=true npx wdio wdio.namespacedata.js
# _BROWSER=firefox npx wdio wdio.namespacedata.js
_BROWSER=chrome npx wdio wdio.namespacedata.js
cd ../..
echo 'chmod -R o+r /coverage/log' | docker exec -i instance1.rockylinux-apache-php-mariadb-pyshacl bash
echo 'chmod -R o+r /coverage/log' | docker exec -i instance2.rockylinux-apache-php-mariadb-pyshacl bash
php coverage/tools/createGlobalReportForNamespaceData.php
```

12. Clean logs before new tests:
```bash
echo '/coverage/tools/cleanReport.sh' | docker exec -i instance1.rockylinux-apache-php-mariadb-pyshacl bash
echo '/coverage/tools/cleanReport.sh' | docker exec -i instance2.rockylinux-apache-php-mariadb-pyshacl bash
rm -rf ./coverage/log/*
```

13. Check MediaWiki API for the `PushAll` extension:
```bash
cd test/api/

sudo printf "\n172.19.0.4      database-test1.localdomain\n172.19.0.5      database-test2.localdomain\n172.19.0.2      serverdev-mediawiki1.localdomain\n172.19.0.3      serverdev-mediawiki2.localdomain\n" | sudo tee -a /etc/hosts

chmod +x *.sh
./test01_login.sh
./test02_edit.sh
./test03_upload.sh
./test04_revisions.sh
./test05_filesInPage.sh
./test06_modulesAndTemplatesInPage.sh
./test07_allpages.sh
./test08_categorymembers.sh
./test09_searchPage.sh
./test10_searchCategory.sh
./test11_searchCategoryWanted.sh
```

14. Execute the test suite of the `PushAll` extension:
```bash
cd ./test/wdio/specs/PushAll
chmod +x clean_mediawiki1.sh
chmod +x clean_mediawiki2.sh
./clean_mediawiki1.sh
./clean_mediawiki2.sh
cd ../..
# DEBUG=true npx wdio wdio.pushall.js
# _BROWSER=firefox npx wdio wdio.pushall.js
_BROWSER=chrome npx wdio wdio.pushall.js
cd ../..
echo 'chmod -R o+r /coverage/log' | docker exec -i instance1.rockylinux-apache-php-mariadb-pyshacl bash
echo 'chmod -R o+r /coverage/log' | docker exec -i instance2.rockylinux-apache-php-mariadb-pyshacl bash
php coverage/tools/createGlobalReportForPushAll.php
```

15. Clean logs before new tests:
```bash
echo '/coverage/tools/cleanReport.sh' | docker exec -i instance1.rockylinux-apache-php-mariadb-pyshacl bash
echo '/coverage/tools/cleanReport.sh' | docker exec -i instance2.rockylinux-apache-php-mariadb-pyshacl bash
rm -rf ./coverage/log/*
```

16. Check the code of the `LinkedWiki` extension:
```bash
cd ./servers/mediawiki1/htdocs/w/extensions/LinkedWiki/
composer test
yarn test
```

17. Execute the test suite of the `LinkedWiki` extension:
```bash
cd ./test/wdio/specs/LinkedWiki
chmod +x clean_mediawiki1.sh
./clean_mediawiki1.sh
cd ../..
_BROWSER=chrome npx wdio wdio.linkedwiki.js --spec suite_tests_page.js
cd ./specs/LinkedWiki
./clean_mediawiki1.sh
_BROWSER=chrome npx wdio wdio.linkedwiki.js --spec suite_tests_job.js
echo 'curl -iL -H "Accept: text/turtle" http://serverdev-mediawiki1.localdomain/wiki/Data:Test301' | docker exec -i instance1.rockylinux-apache-php-mariadb-pyshacl bash
cd ./specs/LinkedWiki
./clean_mediawiki1.sh
cd ../../../..
echo 'chmod -R o+r /coverage/log' | docker exec -i instance1.rockylinux-apache-php-mariadb-pyshacl bash
echo 'chmod -R o+r /coverage/log' | docker exec -i instance2.rockylinux-apache-php-mariadb-pyshacl bash
php coverage/tools/createGlobalReportForLinkedWiki.php
```

### Container management

Restart the containers:
```bash
docker compose -f docker-compose_php8.yml start
```

Stop the containers:
```bash
docker compose -f docker-compose_php8.yml stop
```

Check container status:
```bash
docker compose -f docker-compose_php8.yml ps
```

Rebuild container with a new image:
```bash
docker compose -f docker-compose_php8.yml down
docker compose -f docker-compose_php8.yml up -d --force-recreate
```

Start the MediaWiki containers manually:
```bash
docker start instance1.rockylinux-apache-php-mariadb-pyshacl
docker start instance2.rockylinux-apache-php-mariadb-pyshacl
echo 'php /var/www/mediawiki/htdocs/w/maintenance/update.php --quick' | docker exec -i instance1.rockylinux-apache-php-mariadb-pyshacl bash
echo 'php /var/www/mediawiki/htdocs/w/maintenance/update.php --quick' | docker exec -i instance2.rockylinux-apache-php-mariadb-pyshacl bash
```

### Open a Linux shell in the containers

- `http://serverdev-mediawiki1.localdomain/` (`admin` / `dockerpass`):
```bash
docker exec -it instance1.rockylinux-apache-php-mariadb-pyshacl bash
tail /var/log/php-fpm/error.log
tail /var/log/httpd/error_log -f
```

- `http://serverdev-mediawiki2.localdomain/` (`admin` / `dockerpass`):
```bash
docker exec -it instance2.rockylinux-apache-php-mariadb-pyshacl bash
tail /var/log/php-fpm/www-error.log
tail /var/log/httpd/error_log -f
```

- `http://database-test1.localdomain/`:
```bash
docker exec -it instance1.rockylinux-virtuoso7 bash
```

- `http://database-test2.localdomain/`:
```bash
docker exec -it instance2.rockylinux-virtuoso7 bash
```

### Clean everything (containers, images, data)

```bash
rm -rf servers/mediawiki1/htdocs
rm -rf servers/mediawiki2/htdocs
docker compose --file '/home/karima/git/mediawiki-extension-LinkedWiki-CI/docker-compose_php8.yml' --project-name 'mediawiki-extension-linkedwiki-ci' down
docker image prune -a

rm -f servers/mediawiki1/htdocs/w/LocalSettings.php
rm -f servers/mediawiki2/htdocs/w/LocalSettings.php
docker stop instance1.rockylinux-apache-php-mariadb-pyshacl
docker stop instance2.rockylinux-apache-php-mariadb-pyshacl

docker container rm instance1.rockylinux-apache-php-mariadb-pyshacl
docker container rm instance2.rockylinux-apache-php-mariadb-pyshacl
```

### Troubleshooting

#### Host `_gateway` is not allowed to connect to this MariaDB server

```bash
mysql -u root -p
Enter password: dockerpass
mysql> GRANT ALL ON *.* to root@'172.19.0.1' IDENTIFIED BY 'dockerpass';
mysql> FLUSH PRIVILEGES;
mysql> exit
```

### Node & NPM

Install the same version as `actions/setup-node@v3` (`v16.18.1`):
```bash
nvm ls-remote
nvm
nvm install 16.18.1
npm i -g npm@latest
```
