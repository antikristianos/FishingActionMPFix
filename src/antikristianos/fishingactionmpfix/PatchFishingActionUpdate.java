package antikristianos.fishingactionmpfix;

import me.zed_0xff.zombie_buddy.Patch;
import zombie.core.FishingAction;

@Patch(className = "zombie.core.FishingAction", methodName = "update", warmUp = true, strictMatch = true)
public final class PatchFishingActionUpdate {
    private PatchFishingActionUpdate() {}

    @Patch.OnEnter(skipOn = true)
    public static boolean enter(@Patch.This FishingAction action) {
        return FishingCastSync.cancelIfUnequipped(action);
    }
}
