package antikristianos.fishingactionmpfix;

import me.zed_0xff.zombie_buddy.Patch;
import zombie.core.FishingAction;

@Patch(className = "zombie.core.FishingAction", methodName = "start", warmUp = true, strictMatch = true)
public final class PatchFishingActionStart {
    private PatchFishingActionStart() {}

    @Patch.OnExit(suppress = RuntimeException.class)
    public static void exit(@Patch.This FishingAction action) {
        FishingCastSync.open(action);
    }
}
