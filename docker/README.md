## Local docker dev

If you have Docker installed, you can run a server in a container using:
```
docker compose up
```
(first copy `config.lua.dist` into `config.lua`)

It uses ports 7171, 7172, 8080 and 8081. These ports must be not used by another application. 

Tibia Client should log in to URL `http://127.0.0.1:8080`.

Account e-mail is `tfs@tfs`and password is `tfs`. There are characters `GOD` and one for each vocation on account.

OTS files are in real-time synchronization. You can do changes in `data`/`config.lua` and run `/reload all` on GOD character to load changes. You don't have to restart OTS.

Database data is not stored outside docker container. Every `docker compose down`, it resets a database to state from `docker/data.sql`. If you want to add more accounts/characters, put them in that `.sql` file.

#### Database management

MariaDB does not publish any port, so it is not reachable from outside of docker. Only containers of this compose project (`ots`, `phpmyadmin`) can connect to it.

phpMyAdmin is available only from your machine on port `8081`: http://127.0.0.1:8081/index.php?route=/database/structure&db=forgottenserver

You can also open a MariaDB console:
```
docker compose exec mariadb mariadb -u root -proot forgottenserver
```

#### Docker management

To start server:
```
docker compose up
```

To shut down server, press `CTRL+C`.

To reset database:
```
docker compose down
```

To compile TFS again:
```
docker compose build
```
If you often compile and compilation is slow, you can try to replace `RelWithDebInfo` with `Debug` in 2 places in `Dockerfile`.
