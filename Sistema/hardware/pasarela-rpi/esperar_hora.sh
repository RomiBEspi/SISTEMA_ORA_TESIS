#!/bin/sh
# Espera hasta 5 minutos a que el reloj este sincronizado antes de arrancar la pasarela
for i in $(seq 1 60); do
  [ "$(timedatectl show -p NTPSynchronized --value)" = "yes" ] && exit 0
  sleep 5
done
exit 1
