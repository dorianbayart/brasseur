import Foundation

/// Langue de l'interface : celle de macOS (français si l'OS est en français, anglais sinon).
/// Pas de réglage : c'est le choix de langue du système (ou de l'app dans Réglages Système) qui décide.
enum L10n {
    static let isFrench: Bool = {
        let lang = Bundle.main.preferredLocalizations.first ?? Locale.preferredLanguages.first ?? "en"
        return lang.hasPrefix("fr")
    }()
    static let locale = Locale(identifier: isFrench ? "fr" : "en")
}

/// Traduit un texte écrit en français (la clé) vers la langue de l'interface.
func tr(_ key: String) -> String {
    L10n.isFrench ? key : (englishStrings[key] ?? key)
}

/// Variante avec arguments au format printf (%@ pour un texte, %d pour un entier).
func tr(_ key: String, _ args: CVarArg...) -> String {
    String(format: tr(key), locale: L10n.locale, arguments: args)
}

/// Singulier ou pluriel selon la langue (en français, 0 et 1 sont au singulier).
func trn(_ count: Int, _ singular: String, _ plural: String) -> String {
    let useSingular = L10n.isFrench ? count <= 1 : count == 1
    return tr(useSingular ? singular : plural, count)
}

private let englishStrings: [String: String] = [
    // Modèle, journal, notifications
    "Recherche de mises à jour (brew update)": "Checking for updates (brew update)",
    "Installation de %@": "Installing %@",
    "Homebrew n'est pas installé sur ce Mac (ni dans /opt/homebrew, ni dans /usr/local). Installez-le depuis brew.sh, puis relancez Brasseur.":
        "Homebrew isn't installed on this Mac (neither in /opt/homebrew nor in /usr/local). Install it from brew.sh, then reopen Brasseur.",
    "Lecture des paquets installés": "Reading installed packages",
    "Connexion réseau rétablie.": "Network connection restored.",
    "Pas de connexion réseau : les vérifications reprendront à son retour.": "No network connection: checks will resume when it's back.",
    "Hors ligne": "Offline",
    "Pas de connexion réseau : vérification reportée.": "No network connection: check postponed.",
    "La vérification (brew update) a échoué : %@. Nouvel essai dans 15 minutes.":
        "The check (brew update) failed: %@. Trying again in 15 minutes.",
    "Brasseur n'arrive pas à lire la liste des paquets installés : %@": "Brasseur can't read the list of installed packages: %@",
    "brew a répondu dans un format que Brasseur ne comprend pas : %@": "brew replied in a format Brasseur doesn't understand: %@",
    "Mise à jour de %@": "Upgrading %@",
    "Mise à jour de %d paquets": "Upgrading %d packages",
    "Mise à jour de tous les paquets": "Upgrading all packages",
    "Mise à jour des paquets non utilisés": "Upgrading packages not in use",
    "Mise à jour automatique des paquets non utilisés": "Automatically upgrading packages not in use",
    "Pas de connexion réseau : impossible de télécharger les mises à jour.": "No network connection: can't download updates.",
    "Pas mis à jour, car utilisés en ce moment : %@": "Not upgraded because they're in use right now: %@",
    "Pas mis à jour, car utilisés depuis que vous avez lancé la mise à jour : %@":
        "Not upgraded because they came into use after you started the upgrade: %@",
    "Pas mis à jour automatiquement, car ils demandent le mot de passe administrateur : %@":
        "Not upgraded automatically because they need the administrator password: %@",
    "Rien à mettre à jour.": "Nothing to upgrade.",
    "%@ est ouvert : il n'est pas mis à jour, car l'option « Fermer puis relancer les apps ouvertes » est décochée dans les réglages.":
        "%@ is open: it wasn't upgraded because “Quit and relaunch open apps” is off in Settings.",
    "Fermeture de %@…": "Quitting %@…",
    "%@ ne s'est pas fermé, peut-être parce qu'il attend une réponse dans une de ses fenêtres : il n'a pas été mis à jour.":
        "%@ didn't quit, maybe because it's waiting for an answer in one of its windows: it wasn't upgraded.",
    "Relance de %@…": "Relaunching %@…",
    "Le service %@ a été démarré par l'utilisateur %@ : redémarrez-le vous-même avec sudo brew services restart %@.":
        "The %@ service was started by user %@: restart it yourself with sudo brew services restart %@.",
    "Le service %@ n'a pas redémarré : %@": "The %@ service didn't restart: %@",
    "Terminé : %d paquet mis à jour.": "Done: %d package upgraded.",
    "Terminé : %d paquets mis à jour.": "Done: %d packages upgraded.",
    "La mise à jour automatique a échoué pour : %@. Nouvel essai dans 6 heures.":
        "Automatic upgrade failed for: %@. Trying again in 6 hours.",
    "Le téléchargement a été coupé pour : %@. Nouvel essai dans 15 minutes.":
        "The download was cut off for: %@. Trying again in 15 minutes.",
    "Le Mac est en veille : la mise à jour automatique attendra son réveil.":
        "The Mac is asleep: the automatic upgrade will wait until it wakes up.",
    "Mise à jour de Brasseur": "Upgrading Brasseur",
    "Brasseur n'a pas pu se mettre à jour : %@": "Brasseur couldn't upgrade itself: %@",
    "Brasseur se ferme pour se mettre à jour, puis se relance.": "Brasseur quits to upgrade itself, then relaunches.",
    "Brasseur a été mis à jour en version %@.": "Brasseur was upgraded to version %@.",
    "La mise à jour de Brasseur a échoué : %@. Nouvel essai dans 6 heures.": "Upgrading Brasseur failed: %@. Trying again in 6 hours.",
    "La mise à jour a échoué pour : %@.": "The upgrade failed for: %@.",
    "Pas de connexion réseau : installation impossible.": "No network connection: can't install.",
    "%@ est installé.": "%@ is installed.",
    "L'installation de %@ a échoué : %@": "Installing %@ failed: %@",
    "Désinstallation de %@": "Uninstalling %@",
    "%@ est désinstallé.": "%@ is uninstalled.",
    "La désinstallation de %@ a échoué : %@": "Uninstalling %@ failed: %@",
    "Suppression des anciennes versions (brew cleanup)": "Removing old versions (brew cleanup)",
    "Anciennes versions supprimées.": "Old versions removed.",
    "Suppression des dépendances inutiles (brew autoremove)": "Removing unused dependencies (brew autoremove)",
    "Dépendances inutiles supprimées.": "Unused dependencies removed.",
    "Opérations arrêtées à votre demande.": "Operations stopped at your request.",
    "Impossible de régler le lancement à l'ouverture de session : %@": "Couldn't change Launch at login: %@",
    "%d paquet n'a pas pu être mis à jour : le journal de Brasseur explique pourquoi.":
        "%d package couldn't be upgraded: Brasseur's log explains why.",
    "%d paquets n'ont pas pu être mis à jour : le journal de Brasseur explique pourquoi.":
        "%d packages couldn't be upgraded: Brasseur's log explains why.",
    "%d paquet mis à jour": "%d package upgraded",
    "%d paquets mis à jour": "%d packages upgraded",
    "%d nouvelle mise à jour": "%d new update",
    "%d nouvelles mises à jour": "%d new updates",
    "Opération arrêtée.": "Operation stopped.",
    "Délai dépassé : brew ne répondait plus.": "Timed out: brew stopped responding.",
    "brew s'est arrêté avec le code d'erreur %d": "brew exited with error code %d",
    "Impossible de lancer brew : %@": "Could not start brew: %@",
    "brew a besoin du mot de passe administrateur pour continuer. Si vous ne voulez pas faire cette opération, cliquez sur Annuler.":
        "brew needs the administrator password to continue. If you don't want to do this, click Cancel.",
    "App": "App",
    "Formule": "Formula",
    "App pour Mac (un « cask » dans Homebrew)": "Mac app (a “cask” in Homebrew)",
    "Formule : un outil en ligne de commande ou une bibliothèque": "Formula: a command-line tool or a library",
    "%@ n'a pas été mis à jour : il demande le mot de passe administrateur.": "%@ wasn't upgraded: it needs the administrator password.",
    "Mot de passe administrateur": "Administrator password",
    "brew a besoin du mot de passe administrateur pour cette opération. Il est vérifié tout de suite, puis oublié à la fin de l'opération.": "brew needs the administrator password for this operation. It is checked right away, then forgotten when the operation ends.",
    "Mot de passe incorrect, réessayez.": "Incorrect password, try again.",
    "Mot de passe de %@": "Password for %@",
    "Continuer": "Continue",
    "Continuer sans ces apps": "Continue Without These Apps",
    "Version installée": "Installed version",
    "Taille": "Size",
    "calcul en cours…": "calculating…",
    "Emplacement": "Location",
    "Utilisé en ce moment": "In use now",
    "Fermer": "Close",
    "Voir le journal": "Show Log",
    "Suppression hebdomadaire des anciennes versions (brew cleanup)": "Weekly removal of old versions (brew cleanup)",
    "Diagnostic de Homebrew (brew doctor)": "Diagnosing Homebrew (brew doctor)",
    "Diagnostiquer Homebrew (brew doctor)": "Diagnose Homebrew (brew doctor)",
    "Cherche les problèmes de votre installation de Homebrew et les liste dans ce journal":
        "Looks for problems in your Homebrew installation and lists them in this log",
    "brew doctor n'a trouvé aucun problème.": "brew doctor found no problems.",
    "brew doctor a trouvé %d problème possible, décrit ci-dessus.": "brew doctor found %d possible problem, described above.",
    "brew doctor a trouvé %d problèmes possibles, décrits ci-dessus.": "brew doctor found %d possible problems, described above.",
    "brew doctor a échoué : %@": "brew doctor failed: %@",
    "Spotlight ne répond pas : brew a continué sans l'attendre.": "Spotlight is not responding: brew went on without it.",
    "Spotlight ne répond pas, sans doute à cause d'un partage réseau injoignable (%@) : brew a continué sans l'attendre. Démontez le partage bloqué pour que Spotlight et le Finder répondent à nouveau.": "Spotlight is not responding, probably because of an unreachable network share (%@): brew went on without it. Unmount the stuck share so Spotlight and the Finder respond again.",
    "Brasseur reste dans la barre des menus": "Brasseur stays in the menu bar",
    "Image disque occupée : nouvel essai dans 20 secondes…": "Disk image busy: trying again in 20 seconds…",
    "Cliquez pour ouvrir le journal": "Click to open the log",
    "Désinstaller…": "Uninstall…",
    "%@ demande le mot de passe administrateur : il ne sera plus mis à jour automatiquement.": "%@ needs the administrator password: it will no longer be upgraded automatically.",
    "service démarré avec brew services": "service started with brew services",
    "en cours d'exécution : %@": "running: %@",

    // Menus et barre des menus
    "Rechercher les mises à jour": "Check for Updates",
    "Mettre à jour les paquets non utilisés": "Upgrade Packages Not in Use",
    "Tout mettre à jour": "Upgrade All",
    "Supprimer les anciennes versions (brew cleanup)": "Remove Old Versions (brew cleanup)",
    "Supprimer les dépendances inutiles (brew autoremove)": "Remove Unused Dependencies (brew autoremove)",
    "Arrêter les opérations": "Stop Operations",
    "Tout est à jour": "Everything is up to date",
    "En cours : %@": "In progress: %@",
    "Hors ligne : vérifications en pause": "Offline: checks paused",
    "La vérification a échoué : %@": "Check failed: %@",
    "Dernière vérification : %@": "Last checked %@",
    "… et %d autres": "… and %d more",
    "Mettre à jour les paquets non utilisés (%d)": "Upgrade Packages Not in Use (%d)",
    "Tout mettre à jour (%d)": "Upgrade All (%d)",
    "Ouvrir Brasseur": "Open Brasseur",
    // États vides
    "Aucun paquet installé dans cette catégorie.": "No installed packages in this category.",
    "Impossible de lire les paquets": "Can't read packages",
    "La raison est indiquée en haut de la fenêtre.": "The reason is shown at the top of the window.",
    // VoiceOver
    "Erreur": "Error",
    "Information": "Information",
    "Réussi": "Succeeded",
    "Installée : %@. Disponible : %@.": "Installed: %@. Available: %@.",
    // Menu Aide
    "Aide de Brasseur": "Brasseur Help",
    "Questions fréquentes": "Frequently Asked Questions",
    "Mettre à jour Homebrew automatiquement": "Update Homebrew Automatically",
    "brew update ou brew upgrade": "brew update vs brew upgrade",
    "Redémarrer les services brew": "Restart brew Services",
    "Tous les guides": "All Guides",
    "Signaler un problème": "Report a Problem",
    "Réglages…": "Settings…",
    "Quitter Brasseur": "Quit Brasseur",

    // Fenêtre principale
    "Mises à jour": "Updates",
    "Installés": "Installed",
    "Rechercher": "Search",
    "Journal": "Log",
    "Cherche les nouvelles versions avec brew update (⌘R)": "Looks for new versions with brew update (⌘R)",
    "Réglages": "Settings",
    "Réglages de Brasseur (⌘,)": "Brasseur settings (⌘,)",
    "Afficher l'inspecteur": "Show Inspector",
    "Masquer l'inspecteur": "Hide Inspector",
    "Affiche ou masque les détails de la ligne choisie (⌃⌘I)": "Shows or hides details of the selected row (⌃⌘I)",
    "Rechercher…": "Find…",
    "%d autre opération en attente": "%d more operation queued",
    "%d autres opérations en attente": "%d more operations queued",
    "Arrêter": "Stop",
    "Prêt": "Ready",
    "Pas encore vérifié": "Not checked yet",

    // Pastilles d'état
    "en cours": "in progress",
    "en attente": "queued",
    "utilisé": "in use",
    "Mise à jour en cours": "Upgrade in progress",
    "Attend son tour pour être mis à jour": "Waiting its turn to be upgraded",
    "service": "service",
    "Service démarré avec brew services": "Service started with brew services",
    "extension": "extension",
    "Extension lancée par macOS (widget…) : %@. Elle ne bloque pas la mise à jour.":
        "Extension launched by macOS (widget…): %@. It does not block the upgrade.",
    "Extension active": "Active extension",
    "admin": "admin",
    "Demande le mot de passe administrateur : Brasseur ne le met jamais à jour tout seul":
        "Needs the administrator password: Brasseur never upgrades it on its own",
    "épinglé": "pinned",
    "Épinglé avec brew pin : il garde sa version actuelle": "Pinned with brew pin: it keeps its current version",
    "ignoré": "ignored",
    "Ses mises à jour sont ignorées par « Tout mettre à jour » et par la mise à jour automatique":
        "Its updates are skipped by “Upgrade All” and by automatic upgrades",
    "dépendance": "dependency",
    "Installé parce qu'un autre paquet en a besoin": "Installed because another package needs it",
    "obsolète": "deprecated",
    "Obsolète ou désactivé dans Homebrew": "Deprecated or disabled in Homebrew",

    // Mises à jour / Installés
    "Tout": "All",
    "Apps": "Apps",
    "Formules": "Formulae",
    "Mettre à jour la sélection (%d)": "Upgrade Selection (%d)",
    "Les apps ouvertes, les services démarrés et les programmes en cours ne sont pas mis à jour":
        "Open apps, running services and programs in use are not upgraded",
    "Demande votre accord avant de fermer puis relancer une app ouverte": "Asks you before quitting and relaunching an open app",
    "Les apps ouvertes ne sont pas mises à jour": "Open apps are not upgraded",
    "Mise à jour automatique": "Automatic upgrade",
    "Brasseur met à jour tout seul les paquets qui ne sont pas utilisés. Il ne touche pas aux paquets ignorés ou épinglés, ni à ceux qui demandent le mot de passe administrateur.":
        "Brasseur automatically upgrades packages that aren't in use. It leaves ignored and pinned packages alone, as well as those that need the administrator password.",
    "Lecture des paquets…": "Reading packages…",
    "Brasseur recherche les nouvelles versions tout seul.": "Brasseur looks for new versions on its own.",
    "La recherche automatique des mises à jour est désactivée dans les réglages.": "Automatic update checking is turned off in Settings.",
    "Nom": "Name",
    "Disponible": "Available",
    "État": "Status",
    "%d paquet est utilisé en ce moment.": "%d package is in use right now.",
    "%d paquets sont utilisés en ce moment.": "%d packages are in use right now.",
    "Aucun paquet n'est utilisé en ce moment.": "No package is in use right now.",
    "Utilisés": "In Use",
    "Masquer les dépendances": "Hide dependencies",
    "Type": "Type",
    "Version": "Version",
    "Filtrer les paquets installés": "Filter installed packages",
    "En cours…": "In progress…",
    "En attente…": "Queued…",
    "Mettre à jour": "Upgrade",
    "Mettre à jour %@": "Upgrade %@",
    "Ignorer les mises à jour": "Ignore Updates",
    "Ne plus ignorer les mises à jour": "Stop Ignoring Updates",
    "Ouvrir la page du projet": "Open Project Page",
    "Afficher dans le Finder": "Show in Finder",
    "Copier la commande brew upgrade": "Copy brew upgrade Command",
    "Copier la commande brew install": "Copy brew install Command",
    "Désinstaller %@…": "Uninstall %@…",
    "Mettre à jour %d paquets": "Upgrade %d Packages",
    "Fermer, mettre à jour et relancer": "Quit, Upgrade and Relaunch",
    "Mettre à jour et redémarrer le service": "Upgrade and Restart the Service",
    "Mettre à jour quand même": "Upgrade Anyway",
    "Annuler": "Cancel",
    "Désinstaller": "Uninstall",
    "Désinstaller et effacer ses données (--zap)": "Uninstall and Erase Its Data (--zap)",
    "%@ est utilisé en ce moment (%@).": "%@ is in use (%@).",
    "Mettre à jour %@ ?": "Upgrade %@?",
    "Désinstaller %@ ?": "Uninstall %@?",
    "%d mise à jour disponible": "%d update available",
    "%d mises à jour disponibles": "%d updates available",
    "La liste montre aussi %d paquet ignoré ou épinglé.": "The list also shows %d ignored or pinned package.",
    "La liste montre aussi %d paquets ignorés ou épinglés.": "The list also shows %d ignored or pinned packages.",
    "%d paquet": "%d package",
    "%d paquets": "%d packages",

    // Recherche
    "Chercher une app ou une formule": "Search for an app or a formula",
    "Tapez au moins deux caractères : Brasseur cherche dans les noms et les descriptions.":
        "Type at least two characters: Brasseur searches names and descriptions.",
    "Aucun résultat pour « %@ »": "No results for “%@”",
    "Vérifiez l'orthographe ou essayez un autre mot.": "Check the spelling or try another word.",
    "Désactivé dans Homebrew": "Disabled in Homebrew",
    "Obsolète dans Homebrew": "Deprecated in Homebrew",
    "à partir du %@": "from %@",
    "depuis le %@": "since %@",
    "Raison : %@": "Reason: %@",
    "Homebrew conseille à la place : %@": "Homebrew suggests instead: %@",
    "Il ne peut plus être installé. Une copie déjà installée continue de fonctionner, mais ne reçoit plus de mises à jour.": "It can no longer be installed. An existing installation keeps working but gets no more updates.",
    "Il s'installe encore, avec un avertissement, et sera désactivé le %@.": "It can still be installed, with a warning, and will be disabled on %@.",
    "Il s'installe encore, avec un avertissement, mais sera désactivé plus tard.": "It can still be installed, with a warning, but will be disabled later.",
    "il ne se compile plus.": "it no longer builds.",
    "il n'a pas de licence.": "it has no license.",
    "le dépôt de ses développeurs a été archivé : le projet est à l'arrêt.": "its upstream repository is archived: the project has stopped.",
    "le dépôt de ses développeurs a été supprimé.": "its upstream repository was removed.",
    "ses développeurs ne le maintiennent plus.": "it is no longer maintained by its developers.",
    "son site de téléchargement n'est plus joignable de façon fiable.": "its download site is no longer reliably reachable.",
    "ses développeurs ne le prennent plus en charge.": "it is no longer supported by its developers.",
    "ses développeurs l'ont eux-mêmes abandonné (fin de vie).": "its developers have discontinued it themselves (end of life).",
    "c'est une ancienne version, remplacée par une plus récente.": "it is an old version, superseded by a newer one.",
    "le fichier source publié a été modifié après sa sortie.": "its published source file was changed after release.",
    "l'éditeur a arrêté l'app.": "the vendor has discontinued the app.",
    "l'app n'est plus distribuée que sur le Mac App Store.": "the app is now only distributed on the Mac App Store.",
    "l'éditeur ne la propose plus au téléchargement.": "the vendor no longer offers it for download.",
    "elle ne respecte plus les critères d'acceptation de Homebrew.": "it no longer meets Homebrew's acceptance criteria.",
    "elle ne passe pas la vérification Gatekeeper de macOS.": "it does not pass the macOS Gatekeeper check.",
    "Recherche impossible": "Search failed",
    "Rechercher dans Homebrew": "Search Homebrew",
    "installé": "installed",
    "Installé": "Installed",
    "Installer": "Install",
    "Installer %@": "Install %@",
    "Site": "Website",
    "Dépendances": "Dependencies",
    "Commande": "Command",
    "À savoir": "Caveats",
    "Impossible de charger les détails : le Mac est peut-être hors ligne.": "Couldn't load the details: the Mac may be offline.",
    "Hors ligne : installation impossible pour le moment.": "Offline: installation is not possible right now.",

    // Journal et réglages
    "Journal des commandes brew": "brew command log",
    "Copier": "Copy",
    "Effacer": "Clear",
    "Vérification": "Update checks",
    "Rechercher les mises à jour automatiquement": "Check for updates automatically",
    "Fréquence": "Frequency",
    "Toutes les heures": "Every hour",
    "Toutes les 3 heures": "Every 3 hours",
    "Toutes les 6 heures": "Every 6 hours",
    "Toutes les 12 heures": "Every 12 hours",
    "Une fois par jour": "Once a day",
    "Afficher une notification quand des mises à jour sont disponibles ou installées":
        "Show a notification when updates are available or installed",
    "Mise à jour": "Upgrades",
    "Mettre à jour automatiquement les paquets non utilisés": "Automatically upgrade packages not in use",
    "Brasseur installe ces mises à jour après chaque vérification, et dès qu'un paquet n'est plus utilisé. Rien n'est installé pendant que le Mac est en veille. Les paquets ignorés, épinglés ou qui demandent le mot de passe administrateur ne sont jamais mis à jour automatiquement. Après un échec, Brasseur réessaie 6 heures plus tard, ou 15 minutes plus tard si le téléchargement a été coupé.":
        "Brasseur installs these updates after each check, and as soon as a package is no longer in use. Nothing is installed while the Mac is asleep. Ignored and pinned packages, and those that need the administrator password, are never upgraded automatically. After a failure, Brasseur tries again 6 hours later, or 15 minutes later if the download was cut off.",
    "Fermer puis relancer les apps ouvertes": "Quit and relaunch open apps",
    "Brasseur vous demande votre accord avant de fermer une app. Si vous décochez cette option, les apps ouvertes ne sont pas mises à jour.":
        "Brasseur asks you before quitting an app. If you turn this option off, open apps are not upgraded.",
    "Redémarrer un service après sa mise à jour": "Restart a service after upgrading it",
    "Un service est un programme que brew services fait tourner en arrière-plan, comme une base de données.":
        "A service is a program that brew services runs in the background, such as a database.",
    "Application": "Application",
    "Afficher l'icône dans le Dock": "Show icon in the Dock",
    "Ouvrir la fenêtre au lancement": "Open the window at launch",
    "Lancer à l'ouverture de session": "Launch at login",
    "Paquets ignorés": "Ignored packages",
    "Aucun. Pour ignorer les mises à jour d'un paquet, faites un clic droit sur sa ligne et choisissez « Ignorer les mises à jour ».":
        "None. To ignore a package's updates, right-click its row and choose “Ignore Updates”.",
    "Retirer": "Remove",
    "Homebrew": "Homebrew",
    "Télécharger les icônes depuis le site des projets": "Download icons from project websites",
    "Quand l'icône d'une app n'est pas sur le Mac, Brasseur la prend sur le site du projet.": "When an app's icon isn't on the Mac, Brasseur gets it from the project's website.",

    // Confirmation avant de mettre à jour des paquets utilisés
    "Un des paquets à mettre à jour est utilisé en ce moment": "One of the packages to upgrade is in use",
    "%d paquets à mettre à jour sont utilisés en ce moment": "%d packages to upgrade are in use",
    "%@ : l'app sera fermée puis relancée.": "%@: the app will quit, then relaunch.",
    "%@ : le service sera redémarré.": "%@: the service will restart.",
    "… et %d autre": "… and %d more",
    "Mettre à jour et redémarrer les services": "Upgrade and Restart the Services",
    "Mettre à jour seulement l'autre paquet": "Upgrade Only the Other Package",
    "Mettre à jour seulement les %d autres paquets": "Upgrade Only the %d Other Packages",
]
