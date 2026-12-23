# Atelier

Make pictures from a description, on this computer. Atelier asks the desktop's model service (`oculus-models`, ADR 0039)
for a picture and keeps each one in `~/Pictures/Atelier` as a PNG with a small `.json` beside it holding the prompt.

- Written in Vala on GTK 4 and Granite 9. A Flatpak (`com.oculusdesktop.Atelier.yml`).
- Its doors to the model are `xdg-run/oculus-models` (the picture route) and the service's D-Bus name (installing the
  model). No network, and no GPU access of its own: the service decides where the model runs.
- Shapes: square, landscape, portrait, small square and draft (512), for graphics cards of different sizes. Ctrl+Enter
  makes the picture; Stop cancels the wait.
- Without the service or the model it shows a prompt; "Install Image Model" downloads it from inside the app (the default
  is FLUX.2 Klein 4B, about 12 GiB), with a pulsing bar because the service reports no percentages yet.

## Checking it off-screen

`ATELIER_SCREENSHOT=<file>[,<seconds>[,<prompt>]]` makes that picture, saves the window and quits. `OCULUS_MODELS_SOCKET`
points at a different service socket and `ATELIER_DIR` replaces the Pictures folder.

Checked against a stand-in for the service, not a real model.

## Not built yet

Video (needs the service's video route), image to image and editing, negative prompts, a seed field, LoRAs, sending a
picture to Quill, Lectern and Cellmere, and choosing between installed models.
