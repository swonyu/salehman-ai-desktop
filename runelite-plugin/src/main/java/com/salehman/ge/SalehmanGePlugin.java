package com.salehman.ge;

import com.google.inject.Provides;
import java.awt.Color;
import java.awt.Graphics2D;
import java.awt.image.BufferedImage;
import java.util.List;
import java.util.concurrent.ScheduledExecutorService;
import java.util.concurrent.ScheduledFuture;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicBoolean;
import javax.inject.Inject;
import javax.swing.SwingUtilities;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import net.runelite.client.Notifier;
import net.runelite.client.config.ConfigManager;
import net.runelite.client.eventbus.Subscribe;
import net.runelite.client.events.ConfigChanged;
import net.runelite.client.game.ItemManager;
import net.runelite.client.plugins.Plugin;
import net.runelite.client.plugins.PluginDescriptor;
import net.runelite.client.ui.ClientToolbar;
import net.runelite.client.ui.NavigationButton;
import net.runelite.client.ui.overlay.OverlayManager;

/**
 * Salehman GE Flips — a side panel that ranks live Grand Exchange flip
 * opportunities (post-tax margin / ROI / profit-per-limit) from the community
 * prices.runescape.wiki feed. The RuneLite extension version of Salehman AI's
 * Old School RuneScape Grand Exchange feature.
 */
@PluginDescriptor(
	name = "Salehman GE Flips",
	description = "Live Grand Exchange flip finder: post-tax margins, ROI and profit-per-limit from real-time wiki prices.",
	tags = {"grand", "exchange", "ge", "flip", "money", "merch", "price", "osrs"}
)
public class SalehmanGePlugin extends Plugin
{
	private static final Logger log = LoggerFactory.getLogger(SalehmanGePlugin.class);

	boolean hasContact()
	{
		return api != null && api.hasContact();
	}

	@Inject
	private ClientToolbar clientToolbar;

	@Inject
	private FlipFinder flipFinder;

	@Inject
	private GrandExchangeApi api;

	@Inject
	private SalehmanGeConfig config;

	@Inject
	private ItemManager itemManager;

	@Inject
	private ConfigManager configManager;

	@Inject
	private Notifier notifier;

	@Inject
	private OverlayManager overlayManager;

	// Shared RuneLite scheduler — used ONLY to FIRE refreshes on the interval; the actual
	// (blocking) network fetch runs on its own short-lived thread so it never stalls the
	// shared executor that other plugins depend on.
	@Inject
	private ScheduledExecutorService executor;

	private NavigationButton navButton;
	// volatile: written on the client thread (startUp/shutDown) and read on the EDT /
	// the refresh worker — publish visibly so a stale/torn reference can't race.
	private volatile SalehmanGePanel panel;
	// autoTask is armed/cancelled from several threads (startUp, shutDown, ConfigChanged) —
	// volatile + all mutation funnelled through synchronized (re)scheduleAuto/cancelAuto.
	private volatile ScheduledFuture<?> autoTask;
	// debounce config-panel edits (a spinner drag fires many ConfigChanged) into one refresh.
	private volatile ScheduledFuture<?> configRefreshTask;
	private volatile boolean started;
	// latest ranked flips, published for the in-game overlay (read on the render thread).
	private volatile List<FlipItem> latestFlips = java.util.Collections.emptyList();
	private SalehmanGeOverlay overlay;
	// single-flight: drop a refresh if one is already in flight (manual + auto can overlap)…
	private final AtomicBoolean refreshing = new AtomicBoolean(false);
	// …but remember a request that arrived mid-flight (e.g. a sort change) and run it after.
	private final AtomicBoolean pendingRefresh = new AtomicBoolean(false);
	// Starred item ids, persisted as a CSV config value so they survive restarts.
	private final java.util.Set<Integer> favorites = java.util.concurrent.ConcurrentHashMap.newKeySet();
	// Item ids already notified (so a sustained great flip doesn't spam); re-armed each pass
	// against the current snapshot. notifyPrimed makes the first pass a silent baseline.
	private final java.util.Set<Integer> notified = java.util.concurrent.ConcurrentHashMap.newKeySet();
	private boolean notifyPrimed = false;

	@Provides
	SalehmanGeConfig provideConfig(ConfigManager configManager)
	{
		return configManager.getConfig(SalehmanGeConfig.class);
	}

	@Override
	protected void startUp()
	{
		loadFavorites();
		panel = new SalehmanGePanel(this, itemManager);
		navButton = NavigationButton.builder()
			.tooltip("Salehman GE Flips")
			.icon(buildIcon())
			.priority(7)
			.panel(panel)
			.build();
		clientToolbar.addNavigation(navButton);
		overlay = new SalehmanGeOverlay(this, config);
		overlayManager.add(overlay);
		started = true;
		rescheduleAuto();
	}

	/** Latest ranked flips (for the overlay); never null. */
	public List<FlipItem> latestFlips()
	{
		return latestFlips;
	}

	@Override
	protected void shutDown()
	{
		started = false;     // block any in-flight reschedule from re-arming after teardown
		cancelAuto();
		if (configRefreshTask != null)
		{
			configRefreshTask.cancel(false);
			configRefreshTask = null;
		}
		if (overlay != null)
		{
			overlayManager.remove(overlay);
			overlay = null;
		}
		latestFlips = java.util.Collections.emptyList();   // a re-enabled overlay won't show stale data
		final SalehmanGePanel p = panel;
		if (p != null)
		{
			p.stopClock();   // javax.swing.Timer.stop() is thread-safe; prevents a leak per restart
		}
		clientToolbar.removeNavigation(navButton);
		panel = null;
		navButton = null;
	}

	/** Current sort (so the panel's dropdown can initialise to the saved value). */
	public SalehmanGeConfig.SortBy currentSort()
	{
		return config.sortBy();
	}

	/** How many ranked rows to display (the budget plan still spans ALL flips). */
	public int maxResults()
	{
		return Math.max(1, config.maxResults());
	}

	/** Diversification cap for the budget plan: max % of budget per item (0 = off). */
	public int maxAllocationPct()
	{
		return config.maxAllocationPct();
	}

	public boolean isFavorite(int itemId)
	{
		return favorites.contains(itemId);
	}

	/** Star/unstar an item and persist the set (CSV under the "salehmange" config group). */
	public void toggleFavorite(int itemId)
	{
		if (!favorites.remove(itemId))
		{
			favorites.add(itemId);
		}
		String csv = favorites.stream().map(String::valueOf).collect(java.util.stream.Collectors.joining(","));
		configManager.setConfiguration("salehmange", "favorites", csv);
	}

	/** Notify on flips that newly cross the gp/hour threshold — deduped, ≤3/refresh, primed. */
	private void maybeNotify(List<FlipItem> flips)
	{
		if (!config.notifyEnabled() || config.notifyMinGpPerHour() <= 0)
		{
			notifyPrimed = false;   // re-prime (silent baseline) next time it's enabled
			return;
		}
		boolean firstPass = !notifyPrimed;
		notifyPrimed = true;
		for (FlipItem f : selectNotifications(flips, config.notifyMinGpPerHour(), notified, firstPass, 3))
		{
			notifier.notify("Salehman GE: " + f.name + " ~"
				+ Math.round(f.realizedGpPerHour) + " gp/h (post-tax)");
		}
	}

	/**
	 * Pure notification gating (no RuneLite deps, so it's unit-tested): mutates {@code notified}
	 * and returns the flips to alert on. {@code firstPass} seeds a silent baseline (alert only on
	 * genuine NEW crossings afterwards); re-arms by snapshot so an item that drops below threshold
	 * OR leaves the list can alert again on a true re-cross; caps the burst at {@code cap}.
	 */
	static List<FlipItem> selectNotifications(List<FlipItem> flips, double threshold,
		java.util.Set<Integer> notified, boolean firstPass, int cap)
	{
		java.util.Set<Integer> hot = new java.util.HashSet<>();
		for (FlipItem f : flips)
		{
			if (f.realizedGpPerHour >= threshold)
			{
				hot.add(f.id);
			}
		}
		if (firstPass)
		{
			notified.clear();
			notified.addAll(hot);
			return java.util.Collections.emptyList();
		}
		List<FlipItem> fire = new java.util.ArrayList<>();
		for (FlipItem f : flips)
		{
			if (f.realizedGpPerHour >= threshold && fire.size() < cap && notified.add(f.id))
			{
				fire.add(f);
			}
		}
		notified.retainAll(hot);
		return fire;
	}

	/** Fetch a recent price sparkline for one item off the EDT; deliver mids (or null) on the EDT. */
	public void requestSparkline(int itemId, java.util.function.Consumer<int[]> onResult)
	{
		if (!started || !hasContact())
		{
			SwingUtilities.invokeLater(() -> onResult.accept(null));
			return;
		}
		new Thread(() ->
		{
			int[] mids;
			try
			{
				mids = Sparkline.mids(api.timeseries(itemId, "5m"));
			}
			catch (Exception ex)
			{
				log.debug("sparkline fetch failed for {}", itemId, ex);
				mids = null;
			}
			final int[] result = mids;
			SwingUtilities.invokeLater(() -> onResult.accept(result));
		}, "salehman-ge-spark").start();
	}

	private void loadFavorites()
	{
		favorites.clear();
		String csv = configManager.getConfiguration("salehmange", "favorites");
		if (csv != null && !csv.isEmpty())
		{
			for (String part : csv.split(","))
			{
				try
				{
					favorites.add(Integer.parseInt(part.trim()));
				}
				catch (NumberFormatException ignored)
				{
					// skip a corrupt entry rather than fail to load the rest
				}
			}
		}
	}

	/** Panel sort dropdown → persist the choice; the resulting ConfigChanged re-ranks. */
	public void setSortAndRefresh(SalehmanGeConfig.SortBy sort)
	{
		configManager.setConfiguration("salehmange", "sortBy", sort);
		// onConfigChanged fires from setConfiguration and calls refresh() — no double-refresh here.
	}

	/** Re-arm (or cancel) the auto-refresh timer to match the current config. */
	private synchronized void rescheduleAuto()
	{
		cancelAutoLocked();
		if (started && hasContact() && config.autoRefresh() && config.refreshSeconds() > 0)
		{
			long s = config.refreshSeconds();
			autoTask = executor.scheduleWithFixedDelay(this::refresh, s, s, TimeUnit.SECONDS);
		}
	}

	private synchronized void cancelAuto()
	{
		cancelAutoLocked();
	}

	private void cancelAutoLocked()
	{
		if (autoTask != null)
		{
			autoTask.cancel(false);
			autoTask = null;
		}
	}

	@Subscribe
	public void onConfigChanged(ConfigChanged e)
	{
		if (!"salehmange".equals(e.getGroup()))
		{
			return;
		}
		String key = e.getKey();
		if ("autoRefresh".equals(key) || "refreshSeconds".equals(key))
		{
			rescheduleAuto();
			return;
		}
		// favourites is panel-managed; the overlay reads latest flips live each frame — neither
		// needs a re-fetch. Everything else changes the ranked set/display, so re-rank — but
		// DEBOUNCED, since a config-panel spinner drag fires a rapid stream of ConfigChanged.
		if ("favorites".equals(key) || "overlayEnabled".equals(key) || "overlayCount".equals(key))
		{
			return;
		}
		scheduleConfigRefresh();
	}

	/** Coalesce a burst of config edits into a single trailing refresh (~400ms after the last). */
	private synchronized void scheduleConfigRefresh()
	{
		if (configRefreshTask != null)
		{
			configRefreshTask.cancel(false);
			configRefreshTask = null;
		}
		if (started && hasContact())
		{
			configRefreshTask = executor.schedule(this::refresh, 400, TimeUnit.MILLISECONDS);
		}
	}

	/**
	 * Fetch + rank off the EDT (network), then push results back on the EDT. Triggered by
	 * the panel's refresh button and the auto-refresh timer. Single-flight: a refresh that
	 * arrives while one is already running is dropped rather than piling up.
	 */
	public void refresh()
	{
		final SalehmanGePanel p = panel;
		if (p == null)
		{
			return;
		}
		if (!started || !hasContact())
		{
			return;
		}
		if (!refreshing.compareAndSet(false, true))
		{
			// A refresh is already running (e.g. an auto tick); remember this request and
			// run it once that finishes, so a sort change is never silently dropped.
			pendingRefresh.set(true);
			return;
		}
		// setLoading touches Swing — auto-refresh fires off the EDT, so marshal it on.
		SwingUtilities.invokeLater(() -> { if (p == panel) p.setLoading(true); });
		new Thread(() ->
		{
			try
			{
				List<FlipItem> flips = flipFinder.findFlips(config);
				if (!started)
				{
					return;   // disabled mid-fetch — don't resurrect state or fire notifications
				}
				latestFlips = flips;   // publish for the in-game overlay
				maybeNotify(flips);
				// `p == panel` guards a late result landing after shutDown() (panel→null)
				// or a panel swap — don't mutate a detached panel. (panel is volatile.)
				SwingUtilities.invokeLater(() -> { if (p == panel) p.setFlips(flips); });
			}
			catch (Exception ex)
			{
				log.warn("GE flip refresh failed", ex);
				SwingUtilities.invokeLater(() -> { if (p == panel) p.showError("Couldn't reach the price feed — try again."); });
			}
			finally
			{
				refreshing.set(false);
				if (pendingRefresh.compareAndSet(true, false))
				{
					refresh();   // honour a request that arrived while this one was in flight
				}
			}
		}, "salehman-ge-refresh").start();
	}

	/** Generate the toolbar icon in code so no binary resource is needed. */
	private static BufferedImage buildIcon()
	{
		BufferedImage img = new BufferedImage(24, 24, BufferedImage.TYPE_INT_ARGB);
		Graphics2D g = img.createGraphics();
		g.setColor(new Color(0xE0, 0x2B, 0x20));
		g.fillRoundRect(2, 2, 20, 20, 7, 7);
		g.setColor(Color.WHITE);
		g.setFont(g.getFont().deriveFont(14f).deriveFont(java.awt.Font.BOLD));
		g.drawString("G", 7, 18);
		g.dispose();
		return img;
	}
}
