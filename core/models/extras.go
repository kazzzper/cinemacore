package models

// CaptionHit is one provider caption offered by a free-text search. It carries
// no timing; picking it downloads the file through the normal caption path.
type CaptionHit struct {
	Title   string `json:"title,omitempty"`
	Lang    string `json:"lang"`
	Name    string `json:"name,omitempty"`
	URL     string `json:"url"`
	Format  string `json:"format,omitempty"`
	Release string `json:"release,omitempty"`
}

// FilterGroup is one chip group from the provider's filter schema.
type FilterGroup struct {
	Key    string   `json:"key"`
	Title  string   `json:"title"`
	Values []string `json:"values"`
}

// FilterSelection is the chip pair a browse request narrows by. Empty values
// mean "all".
type FilterSelection struct {
	Genre string `json:"genre,omitempty"`
	Year  string `json:"year,omitempty"`
}

// Person is one cast member with the titles in the loaded catalogue that
// credit them.
type Person struct {
	Name   string    `json:"name"`
	Role   string    `json:"role,omitempty"`
	Avatar string    `json:"avatar,omitempty"`
	Titles []Subject `json:"titles"`
}

// LiveCountry is one country in the Live TV catalogue.
type LiveCountry struct {
	Code string `json:"code"`
	Name string `json:"name"`
	Flag string `json:"flag,omitempty"`
}

// LiveStream is one channel source. Only the HLS URL is handed to a player.
type LiveStream struct {
	URL  string `json:"url"`
	Type string `json:"type,omitempty"`
	Name string `json:"name,omitempty"`
}

// LiveChannel is one Live TV channel entry.
type LiveChannel struct {
	ID      string       `json:"id"`
	Title   string       `json:"title"`
	Country string       `json:"country,omitempty"`
	Logo    string       `json:"logo,omitempty"`
	Streams []LiveStream `json:"streams,omitempty"`
}

// LiveChannelPage is one page of a country's channels.
type LiveChannelPage struct {
	Items   []LiveChannel `json:"items"`
	Page    int           `json:"page"`
	HasMore bool          `json:"hasMore"`
	Total   int           `json:"total,omitempty"`
}
