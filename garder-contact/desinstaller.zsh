#!/bin/zsh
# Retire « Garder contact » : ferme l'application, puis supprime ses rappels programmés, ses préférences et
# l'application. Les personnes et leurs carnets (~/Library/Application Support/Garder contact) sont conservés.
emulate -R zsh
unalias -a
PATH=/usr/bin:/bin:/usr/sbin:/sbin
etiquette=local.garder-contact.rappels
donnees="$HOME/Library/Application Support/Garder contact"
# L'application est celle qui contient ce script. Lancé depuis le dépôt, il prend celle du
# dossier Applications.
app=${0:A:h:h:h}
if [[ ${app:t} != "Garder contact.app" ]]; then
  app="/Applications/Garder contact.app"
  [[ -d $app ]] || app="$HOME/Applications/Garder contact.app"
fi
launchctl bootout gui/$UID/$etiquette 2>/dev/null
pkill -x GarderContact 2>/dev/null
rm -f "$HOME/Library/LaunchAgents/$etiquette.plist"
defaults delete local.garder-contact 2>/dev/null
rm -rf "$HOME/Library/Saved Application State/local.garder-contact.savedState"
if [[ -d $app ]]; then
  rm -rf $app
  print -r -- "Garder contact est désinstallé ($app)."
else
  print -r -- "Les rappels sont retirés. L'application n'a pas été trouvée."
fi
if [[ -d $donnees ]]; then
  print -r -- "Tes personnes et leurs carnets restent dans « $donnees ». Mets ce dossier à la corbeille pour les supprimer aussi."
fi
