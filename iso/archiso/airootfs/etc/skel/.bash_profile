# SigmaOS live session — boot straight to the Hyprland desktop on tty1.
# Falls back to a normal shell on SSH, other VTs, or if Hyprland exits.
[[ -f ~/.bashrc ]] && . ~/.bashrc

# SigmaOS prompt
if command -v starship >/dev/null 2>&1; then
    eval "$(starship init bash)"
fi

# SigmaOS environment
export EDITOR="${EDITOR:-nvim}"
export VISUAL="${VISUAL:-nvim}"
export TERMINAL="${TERMINAL:-foot}"

if [ -z "${SSH_TTY:-}" ] && [ -z "${WAYLAND_DISPLAY:-}" ] && [ "${XDG_VTNR:-}" = "1" ]; then
    # Software-rendering fallbacks: lets Hyprland/Waybar run on VMs,
    # remote desktops, and GPUs without working GL. WLR_DRM_NO_ATOMIC is
    # deliberately NOT set — simple DRM drivers (bochs-drm) fail legacy
    # modeset commits, and wlroots auto-selects atomic when supported.
    export WLR_RENDERER="${WLR_RENDERER:-pixman}"
    export LIBGL_ALWAYS_SOFTWARE="${LIBGL_ALWAYS_SOFTWARE:-1}"
    export GALLIUM_DRIVER="${GALLIUM_DRIVER:-llvmpipe}"
    # Hyprland needs an EGL-capable GPU — it fails to create a renderer on
    # GPU-less virtual devices (bochs, virtio-gpu without virgl) and leaves
    # a black screen. A DRM render node only exists when a GPU driver with
    # render support is loaded, so its absence means sway (wlroots pixman)
    # is the session that can actually display. SIGMAOS_SESSION overrides.
    case "${SIGMAOS_SESSION:-auto}" in
        hyprland)
            command -v Hyprland >/dev/null 2>&1 && Hyprland ;;
        sway)
            command -v sway >/dev/null 2>&1 && sway ;;
        *)
            if compgen -G "/dev/dri/renderD*" >/dev/null \
                && command -v Hyprland >/dev/null 2>&1; then
                Hyprland
            elif command -v sway >/dev/null 2>&1; then
                sway
            fi ;;
    esac
fi
