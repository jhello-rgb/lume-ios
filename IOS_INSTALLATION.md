# Installer Lume sur un iPhone

La cible iOS se trouve déjà dans le dossier `ios/`. La compilation finale doit
être faite sur un Mac, car Apple impose Xcode pour signer une application iPhone.

## Test sur son propre iPhone

1. Installer Xcode et Flutter sur le Mac.
2. Copier tout le dossier `lume_gallery` sur le Mac, y compris
   `cloud.local.json`.
3. Dans un terminal ouvert dans `lume_gallery`, exécuter `flutter pub get`.
4. Ouvrir `ios/Runner.xcworkspace` avec Xcode.
5. Dans **Runner > Signing & Capabilities**, sélectionner son compte Apple dans
   **Team** et laisser **Automatically manage signing** activé.
6. Brancher l’iPhone, le choisir en haut de Xcode, puis appuyer sur **Run**.
7. Si l’iPhone le demande, activer **Réglages > Confidentialité et sécurité >
   Mode développeur**.

## Produire un fichier pour TestFlight

Après avoir configuré la signature Apple dans Xcode :

```text
flutter build ipa --release --dart-define-from-file=cloud.local.json
```

Le fichier est créé dans `build/ios/ipa/`. Une distribution TestFlight ou App
Store demande l’adhésion à l’Apple Developer Program.

## Vérifications à faire sur un vrai iPhone

- Autoriser l’accès complet à Apple Photos.
- Tester une photo stockée uniquement dans iCloud.
- Vérifier une retouche, une vidéo, un changement de date et un album Apple
  Photos.
- Tester le coffre privé puis la restauration d’une photo.
- Ouvrir un lien d’invitation `lume://join?...`.
- Télécharger un média d’un album partagé en qualité originale.
