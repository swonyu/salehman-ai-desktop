package com.salehman.ge;

import java.util.regex.Pattern;

/** The optional feed identifies its operator by a public project issues page.
 * The page is used only as a header value. The plugin never fetches it.
 */
final class PriceFeedContact
{
	static final String PROPERTY = "salehmange.publicIssuesUrl";
	static final String OFFLINE = "Price feed off. Set a public contact first.";

	private static final Pattern ISSUES_PAGE = Pattern.compile(
		"https://github\\.com/[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,37}[a-zA-Z0-9])?"
			+ "/[a-zA-Z0-9][a-zA-Z0-9_.-]{0,99}/issues/?");

	private PriceFeedContact() {}

	static String userAgent(String contact)
	{
		if (contact == null || !ISSUES_PAGE.matcher(contact).matches()
			|| contact.matches("(?i)https://github\\.com/OWNER/REPOSITORY/issues/?"))
		{
			return null;
		}
		return "Salehman-GE-Flips/1.0 (RuneLite plugin; contact " + contact + ")";
	}
}
