package antikristianos.fishingactionmpfix;

import me.zed_0xff.zombie_buddy.Patch;
import zombie.characters.IsoPlayer;
import zombie.network.IConnection;

@Patch(className = "zombie.network.GameServer", methodName = "disconnectPlayer", warmUp = true, strictMatch = true)
public final class PatchGameServerDisconnectPlayer {
    private PatchGameServerDisconnectPlayer() {}

    @Patch.OnEnter
    public static void enter(@Patch.Argument(0) IsoPlayer player, @Patch.Argument(1) IConnection connection) {
        FishingCastSync.disconnect(player);
    }
}
