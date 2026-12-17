package com.salehman.ge;

import java.io.IOException;
import org.junit.Test;
import static org.junit.Assert.*;

public class PriceFeedContactTest
{
	// A dummy string checked in memory. No lookup, network transport or player is involved.
	private static final String PAGE = "https://github.com/fixture-project/example-contact-check/issues";

	@Test
	public void missingOrUnsafeContactKeepsFeedDisabled()
	{
		assertNull(PriceFeedContact.userAgent(null));
		for (String value : new String[] {
			"", " ", "contact", "https://github.com/OWNER/REPOSITORY/issues", PAGE + "/extra", PAGE + "?query=1", PAGE + "#fragment",
			PAGE.replace("https", "http"), PAGE.replace("github.com", "invalid.example"),
			PAGE.replace("https://", "https://@"), PAGE + "\r\nX-Header: 1"
		})
		{
			assertNull(PriceFeedContact.userAgent(value));
		}
	}

	@Test
	public void contactOnlyFormsAnIdentificationHeader()
	{
		String header = PriceFeedContact.userAgent(PAGE);
		assertTrue(header.startsWith("Salehman-GE-Flips/"));
		assertTrue(header.contains(PAGE));
	}

	@Test
	public void everyApiPathStopsBeforeTouchingTransport() throws Exception
	{
		GrandExchangeApi api = new GrandExchangeApi(null, null, null);
		assertFalse(api.hasContact());
		assertThrows(IOException.class, api::mapping);
		assertThrows(IOException.class, api::latest);
		assertThrows(IOException.class, api::volumes);
		assertThrows(IOException.class, () -> api.timeseries(1, "5m"));
	}
}
