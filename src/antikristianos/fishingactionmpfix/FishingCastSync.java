package antikristianos.fishingactionmpfix;

import java.lang.reflect.Field;
import java.util.concurrent.atomic.AtomicLong;
import me.zed_0xff.zombie_buddy.Exposer;
import se.krka.kahlua.vm.KahluaTable;
import zombie.Lua.LuaManager;
import zombie.characters.IsoPlayer;
import zombie.core.FishingAction;
import zombie.inventory.InventoryItem;
import zombie.network.GameServer;

/** Tie the Lua reports to the accepted native action, including after byte ID reuse. */
@Exposer.LuaClass(name = "FishingActionMPFix.FishingCastSync")
public final class FishingCastSync {
    private static final AtomicLong NEXT_CAST = new AtomicLong();
    private static final Field ROD = field("fishingRod");
    private static final Field PICKUP = field("fishForPickUp");
    private static final Field ITEM_ID = field("fishingRodId");

    private FishingCastSync() {}

    private static Field field(String name) {
        try {
            Field field = FishingAction.class.getDeclaredField(name);
            field.setAccessible(true);
            return field;
        } catch (ReflectiveOperationException | RuntimeException error) {
            FixLog.fishingSyncFailure("resolve the cast binding", error);
            return null;
        }
    }

    public static void open(FishingAction action) {
        if (!GameServer.server || action == null || ROD == null || ITEM_ID == null) return;
        try {
            IsoPlayer owner = VanillaActionAccess.castOwner(action);
            if (owner == null || GameServer.getConnectionFromPlayer(owner) == null) return;
            KahluaTable rod = (KahluaTable) ROD.get(action);
            int itemId = ITEM_ID.getInt(action);
            if (rod == null || rod.rawget("player") != owner
                    || !(rod.rawget("rodItem") instanceof InventoryItem item) || item.getID() != itemId) return;

            // FishingAction.start has just called cast(). Keep the accepted square as
            // fallback until the client supplies the landing point inside that square.
            double cast = NEXT_CAST.incrementAndGet();
            byte id = VanillaActionAccess.castId(action);
            KahluaTable message = LuaManager.platform.newTable();
            message.rawset("p", (double) owner.getOnlineID());
            message.rawset("a", (double) id);
            message.rawset("r", (double) itemId);
            message.rawset("c", cast);
            bind(rod, id, cast);
            GameServer.sendServerCommand(owner, "FishingActionMPFix", "castReady", message);
        } catch (ReflectiveOperationException | RuntimeException error) {
            FixLog.fishingSyncFailure("open the accepted cast", error);
        }
    }

    // Called only for an existing FishingAction. The common path checks the
    // actual item reference and never scans the action queue or sends a packet.
    public static boolean cancelIfUnequipped(FishingAction action) {
        if (!GameServer.server || action == null || ROD == null) return false;
        boolean removed = false;
        try {
            KahluaTable rod = (KahluaTable) ROD.get(action);
            if (rod == null || !(rod.rawget("player") instanceof IsoPlayer owner)) return false;
            Object item = rod.rawget("rodItem");
            if (item != null && item == owner.getPrimaryHandItem()) return false;
            if (VanillaActionAccess.castOwner(action) != owner
                    || !VanillaActionAccess.removeCast(action)) return false;

            removed = true;
            // Vanilla destroy() clears the slot by online ID alone. A stale
            // action may never destroy the float of a later cast or connection.
            KahluaTable registry = bobbers();
            Object bobber = rod.rawget("bobber");
            if (bobber instanceof KahluaTable current && current.rawget("player") == owner
                    && current.rawget("fishingRod") == rod && registry != null
                    && registry.rawget((double) owner.getOnlineID()) == current) {
                action.stop();
                clearBobber(registry, owner, current);
            }
            forgetCatch(owner);
            if (rod.rawget("fampCast") instanceof Double cast && GameServer.getConnectionFromPlayer(owner) != null) {
                KahluaTable message = LuaManager.platform.newTable();
                message.rawset("p", (double) owner.getOnlineID());
                message.rawset("c", cast);
                GameServer.sendServerCommand(owner, "FishingActionMPFix", "castEnded", message);
            }
            return true;
        } catch (ReflectiveOperationException | RuntimeException error) {
            FixLog.fishingSyncFailure("stop a cast after a primary hand change", error);
            return removed;
        }
    }

    private static KahluaTable bobbers() {
        return LuaManager.env != null && LuaManager.env.rawget("Fishing") instanceof KahluaTable fishing
                && fishing.rawget("ServerBobberManager") instanceof KahluaTable registry ? registry : null;
    }

    static void clearBobber(KahluaTable registry, IsoPlayer owner, KahluaTable expected) {
        if (registry == null) return;
        double id = owner.getOnlineID();
        if (registry.rawget(id) instanceof KahluaTable bobber && bobber.rawget("player") == owner
                && (expected == null || expected == bobber)) registry.rawset(id, null);
    }

    private static void forgetCatch(IsoPlayer owner) throws IllegalAccessException {
        if (PICKUP != null && PICKUP.get(null) instanceof java.util.Map<?, ?> catches) catches.remove(owner);
    }

    public static void disconnect(IsoPlayer owner) {
        if (!GameServer.server || owner == null) return;
        // The character was already saved. Drop transient state without rolling
        // lure consumption or sending inventory commands to a closed connection.
        try {
            clearBobber(bobbers(), owner, null);
            VanillaActionAccess.removeDisconnectedCasts(owner);
            forgetCatch(owner);
        } catch (ReflectiveOperationException | RuntimeException error) {
            FixLog.fishingSyncFailure("discard a disconnected cast", error);
        }
    }

    static void bind(KahluaTable rod, byte id, double cast) {
        double x = ((Number) rod.rawget("mpAimX")).doubleValue();
        double y = ((Number) rod.rawget("mpAimY")).doubleValue();
        rod.rawset("spawnBobberX", x + 0.5);
        rod.rawset("spawnBobberY", y + 0.5);
        rod.rawset("fampAction", (double) id);
        rod.rawset("fampCast", cast);
    }

    // The sender is supplied by OnClientCommand, never resolved from a payload ID.
    public static KahluaTable activeRod(IsoPlayer sender, double cast) {
        if (!GameServer.server || sender == null || ROD == null || ITEM_ID == null
                || !Double.isFinite(cast) || cast <= 0 || cast != Math.floor(cast)) return null;
        try {
            FishingAction action = VanillaActionAccess.activeCast(sender);
            if (action == null) return null;
            KahluaTable rod = (KahluaTable) ROD.get(action);
            if (rod == null || rod.rawget("player") != sender || !Double.valueOf(cast).equals(rod.rawget("fampCast"))
                    || !Double.valueOf(VanillaActionAccess.castId(action)).equals(rod.rawget("fampAction"))) return null;
            if (!(rod.rawget("rodItem") instanceof InventoryItem item) || item.getID() != ITEM_ID.getInt(action)
                    || sender.getPrimaryHandItem() != item) return null;
            return rod;
        } catch (ReflectiveOperationException | RuntimeException error) {
            FixLog.fishingSyncFailure("resolve an active cast", error);
            return null;
        }
    }
}
