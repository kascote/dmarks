/// A set of common tracking and advertising query parameters to be removed.
///
/// This list includes parameters from:
/// - Google Analytics (ga, utm_*)
/// - Facebook (fbclid)
/// - Microsoft/Bing (msclkid)
/// - General advertising (_hsenc, _openstat)
/// - Marketing platforms (rb_clickid, s_cid)
const Set<String> _trackingParams = {
  // Google Analytics and AdWords
  'utm_source',
  'utm_medium',
  'utm_campaign',
  'utm_term',
  'utm_content',
  'utm_id',
  'utm_name',
  'utm_cid',
  'utm_reader',
  'utm_viz_id',
  'utm_pubreferrer',
  'utm_swu',
  'utm_loc',
  'ga_source',
  'ga_medium',
  'ga_term',
  'ga_content',
  'ga_campaign',
  'ga_place',
  'gclid',
  '_ga',

  // Facebook
  'fbclid',
  'fb_action_ids',
  'fb_action_types',
  'fb_source',
  'fb_ref',

  // Microsoft/Bing
  'msclkid',

  // Other ad platforms
  'zanpid',
  'z',
  '_openstat',
  'rb_clickid',
  'ir_campaign',
  'ir_ad',
  'ir_affiliate',

  // Email marketing
  '_hsenc',
  '_hsmi',
  'mc_cid',
  'mc_eid',
  'mkt_tok',

  // Generic tracking
  's_cid',
  'ncid',
  'ref',
  'referrer',
  'source',
  'track',
  'tracking',
  'trackingid',
  'campaign_id',
  'impression_id',
  'aff_id',
  'affiliate',
  'coupon',
};

/// Represents the components of a cleaned URL.
typedef CleanedUrl = ({
  String url,
  int removedParams,
});

/// Removes tracking and advertising parameters from a URL.
///
/// Takes a URL string and returns a [CleanedUrl] record containing the cleaned URL
/// and the number of parameters that were removed.
///
/// Parameters:
/// - [uri]: The URL to clean
/// - [additionalParams]: Optional set of additional parameters to remove
/// - [keepParams]: Optional set of parameters to keep even if they match tracking patterns
///
/// Returns a [CleanedUrl] record containing:
/// - url: The cleaned URL string
/// - removedParams: Number of parameters that were removed
///
/// Throws:
/// - [ArgumentError] if the URL is invalid
/// - [FormatException] if the URL cannot be parsed
Uri cleanUrl({
  required Uri uri,
  Set<String>? additionalParams,
  Set<String>? keepParams,
}) {
  // If there are no query parameters, return the original URL
  if (uri.queryParameters.isEmpty) {
    return _removeEmptyQueryParams(uri);
  }

  // Combine default and additional tracking parameters
  final paramsToRemove = {..._trackingParams};
  if (additionalParams != null) {
    paramsToRemove.addAll(additionalParams);
  }

  // Filter out parameters that should be kept
  if (keepParams != null) {
    paramsToRemove.removeAll(keepParams);
  }

  // Create a map of query parameters excluding tracking parameters
  final cleanParams = Map<String, String>.from(uri.queryParameters)
    ..removeWhere((key, _) {
      // Remove exact matches
      if (paramsToRemove.contains(key.toLowerCase())) {
        return true;
      }

      // Remove pattern matches (e.g., utm_*, pk_*)
      // return key.toLowerCase().startsWith('utm_') ||
      return key.toLowerCase().startsWith('pk_') ||
          key.toLowerCase().startsWith('wt_') ||
          key.toLowerCase().startsWith('pk_') ||
          key.toLowerCase().startsWith('dclid') ||
          key.toLowerCase().startsWith('ns_');
    });

  // If no parameters were removed, return the original URL
  if (cleanParams.length == uri.queryParameters.length) {
    return uri;
  }

  // Reconstruct the URL with remaining parameters
  if (cleanParams.isEmpty) return _removeEmptyQueryParams(uri);
  return uri.replace(queryParameters: cleanParams);
}

// hugly hack to remove the trailing ? from the url
// replace queryParameters with an empty map will add the trailing ?
// and using null will remove nothing
Uri _removeEmptyQueryParams(Uri uri) {
  final tmp = uri.replace(queryParameters: {}).toString();
  return Uri.parse(tmp.replaceAll('?', ''));
}
