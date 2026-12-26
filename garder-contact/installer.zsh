#!/bin/zsh
#
# Installe « Garder contact », l'application qui propose chaque jour une personne à qui faire signe.
#
# À lancer dans le Terminal :   zsh installer.zsh
#
# Les fichiers rangés à côté de ce script :
#   Moteur.swift               les règles : qui contacter, quand, et le carnet de chacun
#   GarderContact.swift        la fenêtre, les notifications et le rappel programmé
#   essai/MoteurEssai.swift    les essais du moteur, lancés avant chaque installation
#   Info.plist, AppIcon.icns   la fiche et l'icône de l'application
#   desinstaller.zsh           retire tout ce que ce script installe
#
# Ce que fait ce script, dans l'ordre :
#   1. il vérifie que macOS est en version 14 ou plus récente et que les outils de développement
#      d'Apple sont installés, essaie le moteur dans un dossier temporaire, puis compile
#      l'application. Jusque-là, rien n'est modifié sur le Mac : si une étape échoue, il s'arrête
#      et copie l'erreur dans le presse-papiers ;
#   2. il ferme la version précédente et la remplace par la nouvelle, dans
#      /Applications/Garder contact.app ;
#   3. il ouvre l'application. C'est elle qui programme ses rappels, dans
#      ~/Library/LaunchAgents/local.garder-contact.rappels.plist.
#
# Les personnes, leurs carnets et tes réglages sont dans ~/Library/Application Support/Garder contact.
# Ce script n'y touche jamais.
#
# Il ne demande pas ton mot de passe. Tu peux le relancer autant de fois que tu veux.
#
# Pour tout retirer :   zsh desinstaller.zsh
#

emulate -R zsh                       # options de zsh d'origine, quels que soient tes réglages
unalias -a                           # et aucun raccourci de commande
PATH=/usr/bin:/bin:/usr/sbin:/sbin

dossier=${0:A:h}                     # dossier de ce script : le code source et les autres fichiers y sont
etiquette=local.garder-contact.rappels
nom_app="Garder contact.app"

# signer <app> [options] : pose une signature locale, et n'affiche un message qu'en cas d'échec.
signer() {
  local sortie
  sortie=$(codesign --force ${@:2} --sign - $1 2>&1) || { print -r -- $sortie; return 1 }
}

installer() {
  setopt local_options err_return no_unset pipe_fail   # la première commande qui échoue arrête tout

  # -------------------------------------------------------------------------------------
  # 1. Vérifications et compilation : rien n'est encore modifié sur le Mac.
  # -------------------------------------------------------------------------------------

  local version fichier app
  version=$(sw_vers -productVersion)
  if [[ ${version%%.*} -lt 14 ]]; then
    print -r -- "Garder contact demande macOS 14 ou plus récent (ce Mac a macOS $version)."
    return 1
  fi
  if ! xcode-select -p >/dev/null 2>&1; then
    print -r -- "Les outils de développement d'Apple manquent : lance « xcode-select --install », puis relance ce script."
    return 1
  fi
  for fichier in Moteur.swift GarderContact.swift essai/MoteurEssai.swift Info.plist AppIcon.icns desinstaller.zsh; do
    if [[ ! -f $dossier/$fichier ]]; then
      print -r -- "Le fichier $fichier manque à côté de ce script. Rien n'a été modifié."
      return 1
    fi
  done

  # Dans un Terminal ouvert avec Rosetta, « uname -m » annonce un Mac Intel : sur un Mac à puce Apple,
  # l'application est quand même compilée pour cette puce.
  local architecture=$(uname -m)
  if [[ $(sysctl -n hw.optional.arm64 2>/dev/null || true) == 1 ]]; then architecture=arm64; fi
  local -a drapeaux=(-O -wmo -swift-version 5 -parse-as-library -target "$architecture-apple-macos14.0")
  print -r -- "Essais du moteur, puis compilation de l'application : cela prend moins d'une minute…"
  if ! swiftc $drapeaux $dossier/Moteur.swift $dossier/essai/MoteurEssai.swift -o $travail/essai; then
    print -r -- "Les essais ne se compilent pas. Rien n'a été modifié."
    return 1
  fi
  if ! $travail/essai; then
    print -r -- "Un essai du moteur échoue. Rien n'a été modifié."
    return 1
  fi
  if ! swiftc $drapeaux $dossier/Moteur.swift $dossier/GarderContact.swift -o $travail/GarderContact; then
    print -r -- "L'application ne se compile pas. Rien n'a été modifié."
    return 1
  fi

  # Les fichiers sont recopiés avec « cat », et non « cp », pour ne pas emporter les marques que
  # macOS pose sur un fichier téléchargé.
  local nouvelle=$travail/$nom_app
  mkdir -p $nouvelle/Contents/MacOS $nouvelle/Contents/Resources
  mv $travail/GarderContact $nouvelle/Contents/MacOS/GarderContact
  cat $dossier/Info.plist > $nouvelle/Contents/Info.plist
  cat $dossier/AppIcon.icns > $nouvelle/Contents/Resources/AppIcon.icns
  cat $dossier/desinstaller.zsh > $nouvelle/Contents/Resources/desinstaller.zsh
  # Cette signature laisse l'application demander l'accès à Contacts. Si macOS refuse de démarrer le
  # programme ainsi signé, une signature locale ordinaire la remplace.
  cat > $travail/droits.plist <<'FIN'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>com.apple.security.personal-information.addressbook</key><true/>
</dict>
</plist>
FIN
  if ! signer $nouvelle --options runtime --entitlements $travail/droits.plist \
     || ! $nouvelle/Contents/MacOS/GarderContact --version >/dev/null 2>&1; then
    signer $nouvelle
    if ! $nouvelle/Contents/MacOS/GarderContact --version >/dev/null 2>&1; then
      print -r -- "macOS refuse de démarrer le programme compilé. Rien n'a été modifié."
      return 1
    fi
  fi

  # -------------------------------------------------------------------------------------
  # 2. Remplacement de la version précédente.
  # -------------------------------------------------------------------------------------

  launchctl bootout gui/$UID/$etiquette 2>/dev/null || true
  pkill -x GarderContact 2>/dev/null || true
  repeat 50; do
    pgrep -x GarderContact >/dev/null 2>&1 || break
    sleep 0.1
  done
  if [[ -w /Applications ]]; then app=/Applications/$nom_app; else app=$HOME/Applications/$nom_app; fi
  mkdir -p ${app:h}
  rm -rf "/Applications/$nom_app" "$HOME/Applications/$nom_app"
  if ! mv $nouvelle $app; then
    print -r -- "macOS n'a pas laissé écrire $app. Mets l'ancienne version à la corbeille, puis relance ce script."
    return 1
  fi

  # -------------------------------------------------------------------------------------
  # 3. Ouverture.
  # -------------------------------------------------------------------------------------

  # L'accès à Contacts est accordé à une version précise du programme : macOS doit reposer la question.
  tccutil reset AddressBook local.garder-contact >/dev/null 2>&1 || true
  print -r -- "Garder contact est installé : $app"
  print -r -- "macOS demandera si l'application peut lire tes contacts, puis envoyer des notifications : accepte les deux."
  print -r -- "S'il signale un élément d'arrière-plan « Garder contact », laisse-le autorisé : il déclenche les rappels."
  print -r -- "Pour tout retirer : zsh \"$dossier/desinstaller.zsh\""
  open $app
}

if [[ $UID -eq 0 ]]; then
  print -r -- "Lance ce script sans sudo : il n'a pas besoin de ton mot de passe."
  exit 1
fi
travail=$(mktemp -d) || exit 1
trap 'rm -rf "$travail"' EXIT
installer 2>&1 | tee $travail/rapport.txt
code=${pipestatus[1]}
if (( code != 0 )); then
  print -r -- "L'installation s'est arrêtée."
  if pbcopy < $travail/rapport.txt 2>/dev/null; then
    print -r -- "Le message complet est dans le presse-papiers."
  fi
fi
exit $code
