function clean --description 'Clean pacman cache, orphaned packages, AUR cache, and journal'
    echo ":: Removing pacman download remnants..."
    sudo sh -c 'rm -rf /var/cache/pacman/pkg/download-* 2>/dev/null'
    
    echo ":: Cleaning pacman cache..."
    sudo pacman -Sc --noconfirm
    
    echo ":: Checking for orphaned packages..."
    set -l orphans (pacman -Qtdq)
    if test -n "$orphans"
        sudo pacman -Rns --noconfirm $orphans
    else
        echo "No orphaned packages found."
    end
    
    if command -v yay >/dev/null
        echo ":: Cleaning yay cache..."
        yay -Sc --noconfirm
    end
    
    if command -v paru >/dev/null
        echo ":: Cleaning paru cache..."
        paru -Sc --noconfirm
    end
    
    echo ":: Vacuuming journal logs..."
    sudo journalctl --vacuum-time=3d
    
    echo ":: Emptying trash..."
    trash-empty -f 2>/dev/null
    
    echo "✓ Cleaning complete!"
end
