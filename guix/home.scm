;; SPDX-License-Identifier: GPL-3.0-or-later
(use-modules (gnu home)
             (gnu home services)
             (gnu home services shells)
             (gnu home services fontutils)
             (gnu packages)
             (gnu services)
             (guix gexp)
             (srfi srfi-1))

(define desktop
  (home-environment
   (packages (map specification->package
                   '("hyprland" "waybar" "fuzzel" "mako" "grim" "slurp"
                     "wl-clipboard" "quickshell" "picom")))))

(home-environment
 (inherit desktop)
 ;; Mint owns the login environment. Only the Wayland session imports
 ;; Guix's search paths. X11 starts two executables by absolute path.
 (essential-services
  (remove (lambda (s)
            (memq (service-kind s)
                  (list home-shell-profile-service-type home-fontconfig-service-type)))
          (home-environment-essential-services desktop)))
 (services
  (list (simple-service 'hyprland-files home-xdg-configuration-files-service-type
          `(("hypr/hyprland.lua" ,(local-file "hyprland.lua"))
            ("hypr/start-desktop" ,(local-file "start-desktop"))
            ("hypr/waybar.json" ,(local-file "waybar.json"))
            ("hypr/waybar.css" ,(local-file "waybar.css")))))))
