# РЕД ОС 8 · МИФИ · 265211

Папка подготовки. Результаты появятся после работы на настоящей ВМ. Используйте только новую учебную машину без личных данных. Скрипт меняет PAM, сеть, nginx, учётные записи и форматирует выбранный диск. Перед запуском прочитайте lab.sh.

## 1. Установка на компьютере с Windows

1. Установите [VirtualBox для Windows](https://www.virtualbox.org/wiki/Downloads). Запросите у преподавателя ISO x86_64 именно сертифицированной РЕД ОС 8, контрольную сумму и доступ к репозиторию обновлений. [Страница производителя](https://redos.red-soft.ru/product/downloads/). Сверьте сумму через Get-FileHash в PowerShell с алгоритмом, указанным поставщиком. Стандартная и образовательная редакции требуют отдельного согласования с преподавателем.
2. Создайте ВМ Linux 64-bit, 2 CPU, 4 ГБ ОЗУ, SATA VDI 40 ГБ, сеть NAT, подключите ISO. Пропустите автоматическую установку VirtualBox. В установщике выберите сервер без графики, только системный диск, включите сеть, IPv4 автоматически (DHCP), имя mephi-2026.domain.local. Создайте администратора student с правами sudo и паролем от 12 символов. Завершите установку, извлеките ISO, выключите ВМ.
3. В настройках носителей добавьте второй **новый пустой** SATA VDI размером 5 ГБ. В сети NAT откройте проброс портов. Задайте TCP, IP хоста 127.0.0.1, порт хоста 2222, IP гостя оставьте пустым, порт гостя 22.
4. Загрузите ВМ, войдите как student. В консоли выполните команды ниже. Если активен firewalld, разрешите SSH командой sudo firewall-cmd --add-service=ssh на время переноса. После перезапуска при необходимости повторите её.

~~~bash
sudo dnf install -y openssh-server
sudo systemctl enable --now sshd
getenforce
lsblk -o NAME,SIZE,TYPE,FSTYPE,MOUNTPOINT
sudo ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub
~~~

При Disabled остановитесь и включите SELinux с полной перемаркировкой по инструкции поставщика перед настройкой. Проверьте, что сеть работает. Создайте снимок ВМ до изменений.

## 2. Передача и настройка

Откройте PowerShell **внутри распакованной папки MEPHI**. При первом подключении сверьте отпечаток SSH с консолью ВМ.

~~~powershell
scp -P 2222 .\lab.sh student@127.0.0.1:lab.sh
~~~

Дальше работайте в консоли VirtualBox, поскольку сеть переподключится. Проверьте по размеру, что именно sdb является новым диском 5 ГБ без разделов. Не используйте системный диск. Подтвердите запрос строкой FORMAT /dev/sdb только после проверки.

~~~bash
lsblk -f
sudo bash ~/lab.sh setup /dev/sdb
~~~

Дождитесь сообщения Set passwords and reboot. При ошибке остановитесь, изучите последнюю строку через sudo tail /root/MEPHI/history.out. Для повторного запуска setup восстановите исходный снимок с обоими дисками. Скрипт рассчитан на однократный запуск.

Задайте каждому отдельный учебный пароль. Проверьте, что короткий пароль отклоняется. Не вводите пароли в командную строку как аргументы.

~~~bash
for u in user1 user2 user3 curator1 curator2; do sudo passwd "$u"; done
sudo chage -l user1
sudo reboot
~~~

## 3. Проверка и скриншот

Войдите как student. В другой виртуальной консоли (меню ввода VirtualBox, Ctrl+Alt+F2) проверьте отказ для обоих кураторов с правильными паролями и успешный вход user1. Выйдите через exit. Ограничение в PAM касается службы login. Вернитесь к student и выполните

~~~bash
sudo bash ~/lab.sh collect
~~~

После OK подготовьте архив для копирования и покажите результаты на одном экране.

~~~bash
sudo install -m 600 -o student /root/mephi.tar.gz /home/student/mephi.tar.gz
clear
cat /etc/redos-release || head -3 /etc/os-release
hostname
findmnt -no SOURCE,FSTYPE,TARGET /mephi-web
getenforce
ls -Z /mephi-web/index.html
systemctl is-enabled nginx
systemctl is-active nginx
curl -fsS http://localhost/
~~~

В Windows освободите клавиатуру правым Ctrl, нажмите Win+Shift+S, выделите окно ВМ вместе с командами и выводом. Откройте уведомление и сохраните PNG как mephi-screenshot.png в MEPHI. Проверьте читаемость и отсутствие паролей.

## 4. Сборка папки GitHub

В том же PowerShell внутри MEPHI выполните

~~~powershell
scp -P 2222 student@127.0.0.1:mephi.tar.gz ..\mephi.tar.gz
tar -xzf ..\mephi.tar.gz -C ..
$files = 'mephi-screenshot.png history.out ping.out dnf.out stat.out journalctl.out getcap.out getenforce.out curl.out fstab passwd shadow group pwquality.conf'.Split(' ')
$files | ForEach-Object { if (!(Test-Path $_) -or !(Get-Item $_).Length) { Write-Warning "Отсутствует или пустой файл $_" } }
Get-Content curl.out,getenforce.out,getcap.out,tcpdump.out
~~~

Проверьте содержимое всех файлов. В shadow хеши заменены на REDACTED, сохранены поля срока действия. Согласуйте это с преподавателем. Никогда не публикуйте исходный /etc/shadow. Проверьте также имена, адреса и параметры монтирования. Создайте приватный репозиторий GitHub, выберите Add file → Upload files, перетащите **содержимое** MEPHI в корень и подтвердите Commit changes. Предоставьте преподавателю доступ.

## Что проверяется

| Раздел | Реализация и подтверждение |
|---|---|
| 1 | DHCP в NetworkManager, hostnamectl, четыре запроса в ping.out |
| 2 | Обновление, nginx и libcap-ng-utils через DNF, tcpdump через dnf download и rpm. Прямой rpm виден в history.out, отдельно от dnf.out |
| 3 | GPT, ext4, LABEL=MEPHI_WEB в fstab, ручное монтирование и проверка после перезагрузки |
| 4 | Автозапуск nginx с зависимостью от монтирования, journalctl.out текущей загрузки |
| 5 | setgid и наследуемые ACL, тесты записи всех трёх разработчиков и чтения кураторов, stat.out. Capabilities без setuid, проверка user1 на loopback в tcpdump.out. Постоянный контекст SELinux через semanage |
| 6 | PAM login, 90 дней для обычных пользователей и новых аккаунтов, pwquality 12 символов без скидок за классы символов |
| 7 | index.html и точная проверка строки в curl.out |

history.out содержит трассировку команд скрипта. Ручные действия описаны выше. Обычные ACL наследуются при создании файлов, но владелец может сузить права через chmod, а приложения могут создать файл с режимом 0600. После обновления tcpdump повторно проверьте getcap. Сохраните итоговый снимок **обоих дисков** после проверки. Откат к снимку до настройки удалит изменения.
