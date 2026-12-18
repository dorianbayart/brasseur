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
    "La vérification a échoué : %@": "Check failed: %@",
    "Dernière vérification : %@": "Last checked %@",
    "… et %d autres": "… and %d more",
    "Vérifications en pause": "Checks paused",
    "Vérifié %@": "Checked %@",
    "La vérification a échoué": "Check failed",
    "Réessayer": "Try Again",
    "Téléchargement": "Downloading",
    "Installation": "Installing",
    "%d sur %d": "%d of %d",
    "%@ n'a pas été mis à jour": "%@ wasn't upgraded",
    "%d paquets n'ont pas été mis à jour": "%d packages weren't upgraded",
    "Téléchargement coupé.": "The download was cut off.",
    "La raison est dans le journal.": "See the log for the reason.",
    "Nouvel essai à %@.": "Trying again at %@.",
    "à jour": "up to date",
    "échec": "failed",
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
    "À propos de Brasseur": "About Brasseur",
    "Homebrew en pilote automatique": "Homebrew on autopilot",
    "À propos": "About",
    "Soutenir Brasseur": "Support Brasseur",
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
    "4 h": "4 hours",
    "1 jour": "1 day",
    "7 jours": "7 days",
    "Notifier les mises à jour disponibles et installées":
        "Notify about available and installed updates",
    "Mettre à jour automatiquement les paquets non utilisés": "Automatically upgrade packages not in use",
    "Sauf les paquets ignorés, épinglés ou qui demandent le mot de passe administrateur.":
        "Except ignored or pinned packages, and those that need the administrator password.",
    "Fermer puis relancer les apps ouvertes": "Quit and relaunch open apps",
    "Toujours avec votre accord. Sans cette option, les apps ouvertes ne sont pas mises à jour.":
        "Brasseur always asks before quitting an app. When off, open apps are not upgraded.",
    "Redémarrer un service après sa mise à jour": "Restart a service after upgrading it",
    "Sans redémarrage, un service continue de tourner avec l'ancienne version.":
        "Without a restart, a service keeps running the old version.",
    "Application": "Application",
    "Démarrage": "Startup",
    "Apparence": "Appearance",
    "Ignorés": "Ignored",
    "Ignorés (%d)": "Ignored (%d)",
    "Afficher l'icône dans le Dock": "Show icon in the Dock",
    "Chope de la barre des menus": "Menu bar mug",
    "Ambrée": "Amber",
    "Monochrome": "Monochrome",
    "Le nombre de mises à jour, sur la chope de la barre des menus et sur l'icône du Dock.":
        "The number of updates, on the menu bar mug and on the Dock icon.",
    "Couleur de la pastille": "Badge color",
    "Rouge": "Red",
    "Ouvrir la fenêtre au lancement": "Open the window at launch",
    "Lancer à l'ouverture de session": "Launch at login",
    "Paquets ignorés": "Ignored packages",
    "Aucun. Pour ignorer les mises à jour d'un paquet : clic droit sur sa ligne, puis « Ignorer les mises à jour ».":
        "None. To ignore a package's updates: right-click its row, then “Ignore Updates”.",
    "Ne plus ignorer": "Stop Ignoring",
    "Ne plus ignorer %@": "Stop ignoring %@",
    "Proposer à nouveau": "Suggest Again",
    "Proposer à nouveau %@": "Suggest %@ again",
    "Télécharger les icônes des apps depuis leur site": "Download app icons from their websites",
    "Vie privée : chaque site reçoit une demande de votre Mac. Sans cette option, une icône générique s'affiche.":
        "Privacy: each website receives a request from your Mac. When off, a generic icon is shown.",

    // Délai avant la mise à jour des apps
    "Attendre avant de mettre à jour une app": "Wait before upgrading an app",
    "Non": "No",
    "24 h": "24 hours",
    "3 jours": "3 days",
    "Vous recevez les corrections de sécurité au plus tôt, mais aussi une version infectée si personne ne l'a encore repérée.":
        "You get security fixes as early as possible, but also a compromised version if nobody has spotted it yet.",
    "Une version infectée a le temps d'être repérée et retirée. Les corrections de sécurité arrivent plus tard, sauf si vous cliquez sur « Mettre à jour maintenant ».":
        "A compromised version has time to be spotted and pulled. Security fixes arrive later, unless you click “Upgrade Now”.",
    "Mettre à jour maintenant": "Upgrade Now",
    "Mettre à jour %@ maintenant": "Upgrade %@ Now",
    "Met à jour l'app sans attendre la fin du délai": "Upgrades the app without waiting for the delay to end",
    "dans 1 h": "in 1 hour",
    "dans %d h": "in %d hours",
    "dans %d jour": "in %d day",
    "dans %d jours": "in %d days",
    "Attend jusqu'au %@.": "Waiting until %@.",
    "Version sortie le %@.": "Version released on %@.",
    "Sortie de cette version": "Version released",
    "Fin de l'attente": "Wait ends",
    "Rien à installer pour l'instant": "Nothing to install for now",
    "%d app attend la fin du délai.": "%d app is waiting for the delay to end.",
    "%d apps attendent la fin du délai.": "%d apps are waiting for the delay to end.",
    "Pas encore mis à jour, car leur version est récente : %@": "Not upgraded yet because their version is recent: %@",
    "%@ %@ (attend jusqu'au %@)": "%@ %@ (waiting until %@)",
    "Mis à jour sans attendre davantage, car leurs versions se suivent de trop près depuis 7 jours : %@":
        "Upgraded without waiting any longer, because their versions have been coming too close together for 7 days: %@",

    // Confier des apps à Homebrew
    "À confier": "To Adopt",
    "%d app à confier à Homebrew": "%d app Homebrew can adopt",
    "%d apps à confier à Homebrew": "%d apps Homebrew can adopt",
    "%d app à confier à Homebrew…": "%d app Homebrew can adopt…",
    "%d apps à confier à Homebrew…": "%d apps Homebrew can adopt…",
    "Rien à confier à Homebrew": "Nothing to adopt",
    "Vous l'avez installée vous-même. Une fois confiée, elle est mise à jour avec les autres.":
        "You installed it yourself. Once adopted, it's updated along with the others.",
    "Ses mises à jour attendront votre mot de passe.": "Its updates will wait for your password.",
    "Vous les avez installées vous-même. Une fois confiées, elles sont mises à jour avec les autres.":
        "You installed them yourself. Once adopted, they're updated along with the others.",
    "Les mises à jour des apps « admin » attendront votre mot de passe.": "Updates for “admin” apps will wait for your password.",
    "Une fois confiée, ses mises à jour demanderont le mot de passe administrateur : Brasseur ne la mettra jamais à jour tout seul":
        "Once adopted, its updates will require the administrator password: Brasseur will never upgrade it on its own",
    "Vous ne voulez plus qu'on vous propose les apps restantes. Leur liste est dans les Réglages, onglet « Ignorés ».":
        "You chose not to be asked about the remaining apps. They're listed in Settings, under “Ignored”.",
    "À fermer d'abord": "Quit it first",
    "Fermez l'app pour pouvoir la confier, ou activez « Fermer puis relancer les apps ouvertes » dans les Réglages.":
        "Quit the app so it can be adopted, or turn on “Quit and relaunch open apps” in Settings.",
    "Autres actions": "More Actions",
    "Autres actions pour %@": "More actions for %@",
    "Homebrew gère déjà toutes les apps qu'il connaît sur ce Mac.": "Homebrew already manages every app it knows on this Mac.",
    "Confier": "Adopt",
    "Tout confier (%d)": "Adopt All (%d)",
    "Choisir…": "Choose…",
    "Confier %@ à Homebrew": "Adopt %@ with Homebrew",
    "Confier %@ à Homebrew ?": "Adopt %@ with Homebrew?",
    "Confier %d apps à Homebrew": "Adopt %d Apps with Homebrew",
    "Choisir l'édition de %@": "Choose the edition of %@",
    "Homebrew a plusieurs éditions de cette app : choisissez la vôtre.": "Homebrew has several editions of this app: choose yours.",
    "Homebrew installe sa version à la place de celle-ci. Vos données et vos réglages restent.":
        "Homebrew installs its version in place of this one. Your data and settings stay.",
    "Homebrew prend cette app en charge, dans la version que vous avez.": "Homebrew adopts this app, in the version you have.",
    "macOS empêche Brasseur de modifier %@. Autorisez Brasseur dans « Gestion des apps », puis réessayez.":
        "macOS prevents Brasseur from modifying %@. Allow Brasseur in “App Management”, then try again.",
    "Ouvrir « Gestion des apps »": "Open “App Management”",
    "Ouvrir « Accès complet au disque »": "Open “Full Disk Access”",
    // Autorisations de macOS : désinstallation et Réglages
    "La désinstallation précédente de %@ s'est arrêtée en route : Brasseur la termine.":
        "The previous uninstall of %@ stopped partway: Brasseur is finishing it.",
    "%@ n'est pas entièrement désinstallé : macOS empêche Brasseur d'effacer certaines de ses données. Autorisez Brasseur dans « Accès complet au disque », puis réessayez.":
        "%@ isn't fully uninstalled: macOS prevents Brasseur from erasing some of its data. Allow Brasseur in “Full Disk Access”, then try again.",
    "Pour effacer toutes ses données, Brasseur a parfois besoin de l'accès complet au disque, qu'il n'a pas.":
        "To erase all its data, Brasseur sometimes needs Full Disk Access, which it doesn't have.",
    "Autorisations": "Permissions",
    "Gestion des apps": "App Management",
    "Pour modifier une app installée, par exemple quand vous la confiez à Homebrew.":
        "To modify an installed app, for example when you adopt it with Homebrew.",
    "Accès complet au disque": "Full Disk Access",
    "Pour effacer toutes les données d'une app que vous désinstallez : macOS protège certains de leurs dossiers.":
        "To erase all the data of an app you uninstall: macOS protects some of their folders.",
    "Aucune n'est obligatoire : quand une opération en a besoin, Brasseur vous le dit. Si Brasseur n'est pas dans la liste de Réglages Système, ajoutez-le avec le bouton +.":
        "None is required: when an operation needs one, Brasseur tells you. If Brasseur isn't in the list in System Settings, add it with the + button.",
    "Autorisé": "Allowed",
    "Autoriser…": "Allow…",
    "Autoriser Brasseur dans « %@ »": "Allow Brasseur in “%@”",
    "Homebrew n'a pas pu prendre en charge : %@. La raison est dans le journal.":
        "Homebrew couldn't adopt: %@. See the log for the reason.",
    "%@ ne peut pas être pris en charge tel quel : Homebrew le remplace par la même version.":
        "%@ can't be adopted as is: Homebrew is replacing it with the same version.",
    "L'app est ouverte en ce moment": "The app is open right now",
    "Ne plus proposer": "Don't Suggest Again",
    "Apps à ne pas confier à Homebrew": "Apps not suggested for Homebrew",
    "Une des apps à confier est ouverte": "One of the apps to adopt is open",
    "%d apps à confier sont ouvertes": "%d apps to adopt are open",
    "Fermer, confier et relancer": "Quit, Adopt and Relaunch",
    "Confier seulement l'autre app": "Adopt Only the Other App",
    "Confier seulement les %d autres apps": "Adopt Only the %d Other Apps",
    "Passage de %@ à Homebrew": "Adopting %@ with Homebrew",
    "Passage de %d apps à Homebrew": "Adopting %d apps with Homebrew",
    "Géré par Homebrew maintenant : %@.": "Now managed by Homebrew: %@.",
    "Pas de connexion réseau : impossible de confier des apps à Homebrew.": "No network connection: can't adopt apps.",
    "%@ : Homebrew n'a pas répondu, réessayez plus tard.": "%@: Homebrew didn't answer, try again later.",
    "%@ n'a pas été confié à Homebrew : %@": "%@ wasn't adopted: %@",
    "%@ est plus récent que la version de Homebrew : réessayez quand Homebrew l'aura rattrapé.":
        "%@ is newer than Homebrew's version: try again once Homebrew has caught up.",
    "%@ est ouvert : fermez-le, puis confiez-le à Homebrew.": "%@ is open: quit it, then adopt it.",
    "%@ ne s'est pas fermé, peut-être parce qu'il attend une réponse dans une de ses fenêtres.":
        "%@ didn't quit, maybe because it's waiting for an answer in one of its windows.",
    "%@ n'a pas pu être remis à sa place : %@": "%@ couldn't be put back in place: %@",

    // Liste d'apps : exporter, importer
    "Exporter la liste d'apps…": "Export App List…",
    "Importer une liste d'apps…": "Import App List…",
    "Liste d'apps": "App List",
    "Pour installer les mêmes apps sur un autre Mac": "To install the same apps on another Mac",
    "Exporter…": "Export…",
    "Importer…": "Import…",
    "Les mêmes apps sur un autre Mac": "The same apps on another Mac",
    "Exportez la liste ici, puis importez-la avec Brasseur sur l'autre Mac. Un Brewfile marche aussi : vous pouvez le glisser sur la fenêtre.":
        "Export the list here, then import it with Brasseur on the other Mac. A Brewfile works too: you can drag it onto the window.",
    "Déposez le fichier pour importer la liste d'apps": "Drop the file to import the app list",
    "Exporter la liste d'apps": "Export App List",
    "Importer une liste d'apps": "Import App List",
    "Exporter": "Export",
    "Ouvrir": "Open",
    "Ouvrez ce fichier avec Brasseur sur un autre Mac pour y installer les mêmes apps.":
        "Open this file with Brasseur on another Mac to install the same apps there.",
    "%d app installée sans Homebrew n'y sera pas. Pour l'ajouter, confiez-la d'abord à Homebrew.":
        "%d app installed without Homebrew won't be included. To add it, adopt it first.",
    "%d apps installées sans Homebrew n'y seront pas. Pour les ajouter, confiez-les d'abord à Homebrew.":
        "%d apps installed without Homebrew won't be included. To add them, adopt them first.",
    "Choisissez une liste exportée par Brasseur, ou un Brewfile.": "Choose a list exported by Brasseur, or a Brewfile.",
    "Ce fichier ne contient aucune app ni formule à installer.": "This file has no app or formula to install.",
    "Ce fichier n'a pas pu être lu : ce n'est peut-être pas une liste d'apps.": "This file couldn't be read: it may not be an app list.",
    "Homebrew n'a pas répondu. Fermez cette fenêtre, puis réessayez.": "Homebrew didn't answer. Close this window, then try again.",
    "Import impossible": "Can't Import",
    "Comparaison avec ce Mac…": "Comparing with this Mac…",
    "Rien ne manque sur ce Mac": "Nothing is missing on this Mac",
    "Ce Mac a déjà tout ce que contient la liste.": "This Mac already has everything on the list.",
    "%d paquet de la liste manque sur ce Mac": "%d package on the list is missing from this Mac",
    "%d paquets de la liste manquent sur ce Mac": "%d packages on the list are missing from this Mac",
    "%d autre est déjà installé.": "%d other is already installed.",
    "%d autres sont déjà installés.": "%d others are already installed.",
    "Homebrew ne vérifie pas les dépôts tiers : cochez seulement ce que vous connaissez.":
        "Homebrew doesn't review third-party taps: select only what you know.",
    "%d ligne ignorée : Brasseur n'installe que les apps et les formules de Homebrew.":
        "%d line ignored: Brasseur only installs Homebrew apps and formulae.",
    "%d lignes ignorées : Brasseur n'installe que les apps et les formules de Homebrew.":
        "%d lines ignored: Brasseur only installs Homebrew apps and formulae.",
    "introuvable": "not found",
    "Homebrew ne connaît pas ce nom : le paquet a été retiré, ou vient d'un dépôt tiers":
        "Homebrew doesn't know this name: the package was removed, or comes from a third-party tap",
    "désactivé": "disabled",
    "Homebrew ne permet plus de l'installer": "Homebrew no longer lets you install it",
    "à confier": "to adopt",
    "Cette app est déjà sur ce Mac, installée sans Homebrew : confiez-la depuis la section « À confier »":
        "This app is already on this Mac, installed without Homebrew: adopt it from the To Adopt section",
    "dépôt tiers": "third-party tap",
    "Vient de %@, que Homebrew ne vérifie pas": "Comes from %@, which Homebrew doesn't review",
    "Son installation demande le mot de passe administrateur": "Installing it asks for the administrator password",
    "Tout cocher": "Select All",
    "Tout décocher": "Deselect All",
    "Installer (%d)": "Install (%d)",
    "Installation de %d paquets": "Installing %d packages",
    "Installé depuis la liste : %@.": "Installed from the list: %@.",
    "%d paquets n'ont pas pu être installés : %@. La raison est dans le journal.": "%d packages couldn't be installed: %@. The log says why.",
    "Liste d'apps exportée : %@": "App list exported: %@",
    "La liste d'apps n'a pas pu être exportée : %@": "The app list couldn't be exported: %@",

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
