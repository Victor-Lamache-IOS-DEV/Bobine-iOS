# 🎬 Bobine — iOS

Application iPhone native (SwiftUI) qui accompagne Bobine sur le PC : elle affiche les films du dossier
**Films** de ton Google Drive, les télécharge directement depuis le Drive, les lit avec le moteur VLC
(MKV, HEVC 10 bits, 4K HDR, AC3/DTS, sous-titres intégrés et `.srt`), puis les supprime du téléphone
une fois finis. Les films du Drive ne sont jamais modifiés (lecture seule + `drive.file` pour le seul fichier de synchro).

## Fonctionnalités
- **Accueil** façon Netflix : grande affiche, Reprendre, Sur ce téléphone, Ajoutés récemment, rangées par genre, Déjà vus.
- **Films** : recherche (titre, acteur, réalisateur), filtres (sur le téléphone, non vus, en cours, vus, 4K, genre) et tris (ajout, titre, année, note, durée).
- **Découvrir** (TMDB) : tendances, au cinéma, populaires, mieux notés, par genre, recherche ; fiche avec bande-annonce et où le voir en France ; **Ma liste**.
- **Reprise et Ma liste partagées avec le PC** via `Mon Drive/Bobine Sync` (`iphone.json` écrit par l'app, `pc.json` par Bobine PC). Hors connexion, tout reste lisible ; la synchro se refait au retour du réseau.
- Notification quand un film de Ma liste arrive sur le Drive.
- **Catalogue** du dossier Drive « Films » (et ses sous-dossiers), recherche, affiches TMDB optionnelles.
- **Téléchargement en arrière-plan** (URLSession background) : continue si tu quittes l'app ou verrouilles l'iPhone, avec vitesse et temps restant, reprise après coupure.
- **Lecteur VLC** : ±10 s, barre de progression, choix de la piste audio et des sous-titres (mémorisés par film), reprise là où tu t'es arrêté, plein écran paysage.
- **Suppression automatique** du téléphone à la fin du film (désactivable dans Réglages). Le film reste sur le Drive.
- Fonctionne **hors connexion** pour les films déjà téléchargés.

## Build & installation
Comme les autres apps : à chaque push sur `main`, `.github/workflows/build.yml` génère le projet (XcodeGen),
le signe avec le profil wildcard `Victor Lamache Dev Profile` et publie `Bobine.ipa` dans les artefacts.
Installation avec Sideloadly (Normal Install).

Secrets GitHub du repo :

| Secret | Contenu |
| --- | --- |
| `BUILD_CERTIFICATE_BASE64`, `P12_PASSWORD`, `BUILD_PROVISION_PROFILE_BASE64`, `KEYCHAIN_PASSWORD` | identiques aux autres apps |
| `BOBINE_GOOGLE_CLIENT_ID` | identifiant client OAuth Google de type iOS (`xxxx.apps.googleusercontent.com`) |

Sans `BOBINE_GOOGLE_CLIENT_ID`, l'app utilise l'identifiant inscrit dans `Config.swift`.

## Identifiant Google (une seule fois)
1. https://console.cloud.google.com → créer un projet « Bobine ».
2. *API et services → Bibliothèque* → **Google Drive API** → Activer.
3. *Google Auth Platform* → Commencer : nom « Bobine », audience **Externe**, ton adresse.
4. *Accès aux données* → Ajouter le champ d'application `.../auth/drive.readonly`.
5. *Audience* → **Publier l'application** (statut « En production »). En mode « Test », Google déconnecte l'app tous les 7 jours.
6. *Clients* → Créer un client → type **iOS** → ID du bundle `com.victorlamache.bobinedev`.
7. Copier l'ID client dans le secret `BOBINE_GOOGLE_CLIENT_ID`.

À la première connexion, Google affiche « Google n'a pas validé cette application » : *Paramètres avancés → Accéder à Bobine*. C'est normal pour une app perso.

## Structure
```
Bobine/
├── BobineApp.swift          # entrée, AppDelegate (téléchargements en arrière-plan), thème
├── Services/
│   ├── Config.swift         # réglages, chemins, Keychain, formats
│   ├── GoogleAuth.swift     # OAuth 2 + PKCE avec ASWebAuthenticationSession (sans SDK Google)
│   ├── Drive.swift          # API Google Drive v3 + recherche TMDB
│   ├── Library.swift        # catalogue en cache + progression de lecture
│   └── Downloads.swift      # téléchargements en arrière-plan, copies locales
├── Models/Film.swift        # film, métadonnées, analyse du nom de fichier
└── Views/                   # catalogue, fiche, lecteur VLC, connexion, réglages
```
Dépendance unique : [VLCKit](https://code.videolan.org/videolan/VLCKit) 3.6 via `koombea/vlckit-spm` (lecture MKV/DTS).
