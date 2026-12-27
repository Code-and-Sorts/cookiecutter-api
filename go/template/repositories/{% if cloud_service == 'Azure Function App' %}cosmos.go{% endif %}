package repositories

import (
	"errors"
	"net/http"
	"time"

	"github.com/Azure/azure-sdk-for-go/sdk/azcore"
	"github.com/Azure/azure-sdk-for-go/sdk/azcore/policy"
	"github.com/Azure/azure-sdk-for-go/sdk/azidentity"
	"github.com/Azure/azure-sdk-for-go/sdk/data/azcosmos"
)

func CosmosClientOptions() *azcosmos.ClientOptions {
	// The SDK's first account read ignores the request deadline and could wait a minute on an unreachable Cosmos DB.
	return &azcosmos.ClientOptions{ClientOptions: azcore.ClientOptions{
		Retry: policy.RetryOptions{
			MaxRetries: 1,
			TryTimeout: 3 * time.Second,
			RetryDelay: 500 * time.Millisecond,
		},
	}}
}

func NewCosmosClient(endpoint, key string, options *azcosmos.ClientOptions) (*azcosmos.Client, error) {
	if key != "" {
		cred, err := azcosmos.NewKeyCredential(key)
		if err != nil {
			return nil, err
		}
		return azcosmos.NewClientWithKey(endpoint, cred, options)
	}
	cred, err := azidentity.NewDefaultAzureCredential(nil)
	if err != nil {
		return nil, err
	}
	return azcosmos.NewClient(endpoint, cred, options)
}

// Only substatus 0 is a missing item; others (e.g. 1003, no such container) are config errors and stay 500s.
func IsItemNotFound(err error) bool {
	var respErr *azcore.ResponseError
	if !errors.As(err, &respErr) || respErr.StatusCode != http.StatusNotFound {
		return false
	}
	if respErr.RawResponse == nil {
		return true
	}
	substatus := respErr.RawResponse.Header.Get("x-ms-substatus")
	return substatus == "" || substatus == "0"
}
